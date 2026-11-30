package funkin.online;

import flixel.FlxG;
import flixel.FlxCamera;
import flixel.FlxSprite;
import flixel.text.FlxText;
import flixel.tweens.FlxTween;
import flixel.tweens.FlxEase;
import flixel.util.FlxSave;
import flixel.util.FlxSpriteUtil;
import flixel.util.FlxTimer;
import haxe.Json;
import haxe.crypto.Base64;
import openfl.net.URLLoader;
import openfl.net.URLRequest;
import funkin.Highscore;
import funkin.Conductor;
import funkin.audio.FunkinSound;
import funkin.data.song.SongRegistry;
import funkin.play.PlayState;
import funkin.play.Countdown;
import funkin.ui.MusicBeatState;
import funkin.ui.mainmenu.MainMenuState;
import funkin.ui.title.TitleState;
import funkin.util.TouchUtil;
import funkin.graphics.FunkinSprite;
import funkin.util.FileUtil.FileUtilSandboxed as FileUtil;
import funkin.util.ClipboardUtil;
import funkin.modding.PolymodHandler;
import funkin.ui.freeplay.FreeplayState;
import funkin.ui.FullScreenScaleMode;
import flixel.addons.transition.FlxTransitionableState;
import openfl.display.BitmapData;
import funkin.modding.module.ModuleHandler;

// PARTY MODE + PROFILE PICTURES
//
// partyStart() / partySetup() = 3-4 player matches
// partySplit() = how the arrows get split between players
// PFP_LIST (search it) = all the profile pictures. add new ones in images/online/pfp too
//   (and in server.js PFPS or the server says no)
// uploadCustomPfp() = custom profile pictures
//
// sections in here: aftermatch, party, profile

class FNFOnlineProfile
{
  public function new() {}

  // links to the main file (C = all the shared variables) and the other parts
  public var C:FNFOnline = null;
  public var M_Chat:FNFOnlineChat = null;
  public var M_Colors:FNFOnlineColors = null;
  public var M_Network:FNFOnlineNetwork = null;
  public var M_Owner:FNFOnlineOwner = null;
  public var M_Screens:FNFOnlineScreens = null;
  public var M_Screens2:FNFOnlineScreens2 = null;
  public var M_Screens3:FNFOnlineScreens3 = null;
  public var M_Songs:FNFOnlineSongs = null;
  public var M_Stickers:FNFOnlineStickers = null;

  /** the main file calls this when the mod loads */
  public function linkUp():Void
  @:privateAccess
  {
    C = FNFOnline.instance;
    M_Chat = C.M_Chat;
    M_Colors = C.M_Colors;
    M_Network = C.M_Network;
    M_Owner = C.M_Owner;
    M_Screens = C.M_Screens;
    M_Screens2 = C.M_Screens2;
    M_Screens3 = C.M_Screens3;
    M_Songs = C.M_Songs;
    M_Stickers = C.M_Stickers;
  }


  public function addPlayedWith():Void
  @:privateAccess
  {
    C.playedNames = [];
    if (C.match == null) return;
    var names:Array<String> = [];
    if (C.party)
    {
      for (i in 0...C.partyN) if (i != C.mySlot) names.push(C.partyNames[i]);
    }
    else names.push("" + C.match.opponent);
    var label = new FlxText(0, FlxG.height - 82, FlxG.width, "u played against (tap a name to add or report):", 20);
    label.setFormat(M_Screens.digitFont(), 20, 0xFFAAAAAA, "center", FlxTextBorderStyle.OUTLINE, 0xFF000000);
    label.borderSize = 2;
    C.onlineState.add(label);
    var texts:Array<Dynamic> = [];
    var total:Float = 0;
    for (n in names)
    {
      var t = new FlxText(0, FlxG.height - 52, 0, n, 30);
      t.setFormat(M_Screens.digitFont(), 30, 0xFFFFD84A, "left", FlxTextBorderStyle.OUTLINE, 0xFF000000);
      t.borderSize = 2;
      texts.push(t);
      total += t.width;
    }
    var gap:Float = 50;
    var x:Float = (FlxG.width - total - gap * (texts.length - 1)) / 2;
    for (t in texts)
    {
      t.x = x;
      x += t.width + gap;
      C.onlineState.add(t);
      C.playedNames.push(t);
    }
    C.cardSent = [];
  }


  public function openCard(name:String, ?mode:String):Void
  @:privateAccess
  {
    closeCard();
    if (mode == null) mode = "main";
    C.cardOpen = true;
    C.cardName = name;
    var dim = new FlxSprite(0, 0);
    dim.makeGraphic(FlxG.width, FlxG.height, 0xAA000000);
    var box = new FlxSprite(0, 0);
    box.makeGraphic(640, 470, 0xFF1E1E2E);
    box.screenCenter();
    C.onlineState.add(dim);
    C.onlineState.add(box);
    C.cardParts = [dim, box];
    var title = new FlxText(box.x, box.y + 20, box.width, name, 40);
    title.setFormat(M_Screens.bigFont(), 40, 0xFFFFFFFF, "center", FlxTextBorderStyle.OUTLINE, 0xFF000000);
    title.borderSize = 2;
    C.onlineState.add(title);
    C.cardParts.push(title);
    C.cardBtns = [];
    var y:Float = box.y + 90;
    var opts = [["friend", "ADD FRIEND"], ["report", "REPORT"], ["close", "CLOSE"]];
    var msg = (C.screenName == "chat" && C.chatGlobal) ? C.cardMsg : null;
    if (msg != null)
    {
      opts = [];
      if (msg.mine != true) opts.push(["reply", "REPLY"]);
      if (msg.text != null && msg.text != "") opts.push(["copy", "COPY TEXT"]);
      if (msg.mine != true)
      {
        opts.push(["friend", "ADD FRIEND"]);
        opts.push(["report", "REPORT"]);
      }
      opts.push(["close", "CLOSE"]);
    }
    if (mode == "report")
    {
      title.text = "report " + name + " for:";
      opts = [["cheat", "CHEATING"], ["toxic", "TOXIC / RUDE"], ["name", "BAD NAME"], ["other", "SOMETHING ELSE (type why)"], ["back", "BACK"]];
    }
    for (o in opts)
    {
      var t = new FlxText(box.x, y, box.width, o[1], 30);
      t.setFormat(M_Screens.digitFont(), 30, o[0] == "friend" ? 0xFF7CFF7C : (o[0] == "reply" ? 0xFF7CC8FF : (o[0] == "copy" ? 0xFFFFD84A : ((o[0] == "close" || o[0] == "back") ? 0xFFAAAAAA : 0xFFFF9090))), "center", FlxTextBorderStyle.OUTLINE, 0xFF000000);
      t.borderSize = 2;
      C.onlineState.add(t);
      C.cardParts.push(t);
      C.cardBtns.push({t: t, id: o[0]});
      y += 58;
    }
    if (C.screenName == "chat" && C.chatTypeBox != null)
    {
      M_Chat.chatChromeVis(false);
      M_Chat.renderChat();
    }
  }

  public function closeCard():Void
  @:privateAccess
  {
    for (p in C.cardParts)
    {
      try
      {
        C.onlineState.remove(p, true);
        p.destroy();
      }
      catch (e:Dynamic) {}
    }
    C.cardParts = [];
    C.cardBtns = [];
    C.cardOpen = false;
    if (C.screenName == "chat" && C.chatTypeBox != null)
    {
      M_Chat.chatChromeVis(true);
      M_Chat.renderChat();
    }
  }

  /** REPLY: starts a message that begins with @name and a bit of what they said, then opens the typing box */
  public function startReply(name:String):Void
  @:privateAccess
  {
    C.chatDraft = "@" + name + ": ";
    M_Chat.refreshDraft();
    M_Screens.uiSound("confirmMenu", 1.0);
    M_Screens2.openPopup("chat", false);
  }

  public function copyMsg():Void
  @:privateAccess
  {
    try
    {
      if (C.cardMsg != null && C.cardMsg.text != null && C.cardMsg.text != "")
      {
        var txt = "" + C.cardMsg.text;
        try
        {
          ClipboardUtil.setClipboard(txt);
        }
        catch (e:Dynamic)
        {
          var cb:Dynamic = Type.resolveClass("lime.system.Clipboard");
          if (cb != null) Reflect.setProperty(cb, "text", txt);
        }
        M_Chat.putToast("copied");
      }
    }
    catch (e:Dynamic) {}
  }

  public function matchInfoForReport():String
  @:privateAccess
  {
    if (C.screenName == "chat") return "global chat";
    var s = "";
    try
    {
      if (C.pick != null && C.pick.name != null) s = "song: " + C.pick.name;
    }
    catch (e:Dynamic) {}
    if (C.party) s += (s != "" ? ", " : "") + C.partyN + " player party";
    return s;
  }

  public function sendReport(name:String, why:String):Void
  @:privateAccess
  {
    if (C.cardSent.indexOf(name.toLowerCase()) >= 0)
    {
      M_Chat.putToast("u already reported " + name);
      return;
    }
    C.cardSent.push(name.toLowerCase());
    var info = matchInfoForReport();
    if (C.screenName == "chat") M_Chat.putToast("reported " + name);
    M_Network.send({t: "report", name: name, reason: why + (info != "" ? " (" + info + ")" : "")});
    M_Screens.uiSound("confirmMenu", 1.0);
  }

  /** true = the card used this frame */
  public function updateCard():Bool
  @:privateAccess
  {
    if (!C.cardOpen) return false;
    if (M_Screens.backPressed())
    {
      closeCard();
      return true;
    }
    for (b in C.cardBtns)
    {
      if (!M_Screens.clicked(b.t)) continue;
      var name = C.cardName;
      if (b.id == "friend")
      {
        M_Network.send({t: "friend_add", name: name});
        M_Screens.uiSound("confirmMenu", 1.0);
        closeCard();
      }
      else if (b.id == "cheat")
      {
        sendReport(name, "cheating");
        closeCard();
      }
      else if (b.id == "toxic")
      {
        sendReport(name, "toxic / rude");
        closeCard();
      }
      else if (b.id == "name")
      {
        sendReport(name, "bad name");
        closeCard();
      }
      else if (b.id == "other")
      {
        closeCard();
        C.reportTarget = name;
        M_Screens2.openPopup("report", false);
      }
      else if (b.id == "report")
      {
        M_Screens.uiSound("scrollMenu", 1.0);
        openCard(name, "report");
      }
      else if (b.id == "back")
      {
        M_Screens.uiSound("cancelMenu", 1.0);
        openCard(name, "main");
      }
      else if (b.id == "reply")
      {
        closeCard();
        startReply(name);
      }
      else if (b.id == "copy")
      {
        closeCard();
        copyMsg();
      }
      else closeCard();
      return true;
    }
    return true; // card is on top, nothing under it gets clicks
  }

  public function partyStart(msg:Dynamic):Void
  @:privateAccess
  {
    C.party = msg.party == true;
    if (!C.party)
    {
      C.partyN = 2;
      return;
    }
    C.mySlot = Std.int(msg.slot);
    C.partyNames = [];
    var list:Array<Dynamic> = msg.players;
    for (n in list) C.partyNames.push("" + n);
    C.partyPfps = [];
    var profs:Array<Dynamic> = msg.profiles;
    for (i in 0...C.partyNames.length) C.partyPfps.push(M_Screens.pfpOfProfile(profs != null && i < profs.length ? profs[i] : null));
    C.partyN = C.partyNames.length;
    C.pLeft = [];
    for (i in 0...C.partyN) C.pLeft.push(false);
    partyResetSong();
    C.pRematch = [];
    C.pPickOk = [];
    for (i in 0...C.partyN)
    {
      C.pRematch.push(false);
      C.pPickOk.push(false);
    }
  }

  public function partyResetSong():Void
  @:privateAccess
  {
    C.pScore = [];
    C.pMiss = [];
    C.pAcc = [];
    C.pDone = [];
    C.pReady = [];
    for (i in 0...C.partyN)
    {
      C.pScore.push(0);
      C.pMiss.push(0);
      C.pAcc.push("100");
      C.pDone.push(false);
      C.pReady.push(false);
    }
  }

  /** the players still in the party (not me) */
  public function partyOthers():Array<Int>
  @:privateAccess
  {
    var out:Array<Int> = [];
    for (i in 0...C.partyN) if (i != C.mySlot && !C.pLeft[i]) out.push(i);
    return out;
  }

  /** first player still here picks the song */
  public function partyPicker():Int
  @:privateAccess
  {
    for (i in 0...C.partyN) if (!C.pLeft[i]) return i;
    return C.mySlot;
  }

  /** turn the party into the 1v1 values the rest of the mod uses (leader = "opponent") */
  public function partyRecalc():Void
  @:privateAccess
  {
    if (!C.party) return;
    var others = partyOthers();
    var best = 0;
    var bestI = -1;
    var allDone = true;
    var allReady = true;
    for (i in 0...C.partyN)
    {
      if (i == C.mySlot) continue;
      if (C.pScore[i] > best || bestI < 0)
      {
        best = C.pScore[i];
        bestI = i;
      }
    }
    for (i in others)
    {
      if (!C.pDone[i]) allDone = false;
      if (!C.pReady[i]) allReady = false;
    }
    C.opponentScore = best;
    if (bestI >= 0)
    {
      C.opponentMisses = C.pMiss[bestI];
      C.opponentAcc = C.pAcc[bestI];
    }
    C.opponentFinished = others.length > 0 && allDone;
    C.opponentReady = allReady;
    if (others.length == 0) (C.opponentLeft = true);
    // whos picking now
    var pk = partyPicker();
    C.match.side = pk == C.mySlot ? "bf" : "dad";
    C.match.opponent = pk == C.mySlot ? "the others" : C.partyNames[pk];
  }

  /** party relay stuff. true = handled */
  public function partyRelay(data:Dynamic, slot:Int):Bool
  @:privateAccess
  {
    if (slot < 0 || slot >= C.partyN) return false;
    var type = data.type;
    if (type == "ready")
    {
      C.pReady[slot] = true;
      partyRecalc();
      if (C.inMatch) M_Owner.tryStart();
      return true;
    }
    if (type == "score" || type == "done")
    {
      C.pScore[slot] = Std.int(data.score);
      C.pMiss[slot] = Std.int(data.misses);
      if (data.acc != null) C.pAcc[slot] = "" + data.acc;
      if (type == "done") C.pDone[slot] = true;
      partyRecalc();
      M_Owner.refreshVs();
      return true;
    }
    if (type == "pick_ok")
    {
      C.pPickOk[slot] = true;
      partyCheckPickOk();
      return true;
    }
    if (type == "rematch")
    {
      C.pRematch[slot] = true;
      partyCheckRematch();
      return true;
    }
    if (type == "n") return true;
    if (type == "pick_fail" || type == "pick_no") return true; // that player drops out by themselves
    if (type == "pick")
    {
      // only the picker picks
      if (slot != partyPicker()) return true;
      return false;
    }
    if (type == "mod_ready" || type == "sending" || type == "mod_send_fail" || type == "mod_info")
    {
      if (slot != partyPicker()) return true; // only the pickers mod matters
      return false;
    }
    if (type == "need_mod" || type == "which_mod")
    {
      if (C.mySlot != partyPicker()) return true;
      if (type == "need_mod" && C.partySending) return true; // already uploading it for someone, they all get it
      if (type == "need_mod") (C.partySending = true);
      return false;
    }
    return false;
  }

  public function partyCheckPickOk():Void
  @:privateAccess
  {
    if (!C.party || C.pick == null || C.inMatch || C.mySlot != partyPicker()) return;
    for (i in partyOthers()) if (!C.pPickOk[i]) return;
    M_Screens3.startSong();
  }

  public function partyCheckRematch():Void
  @:privateAccess
  {
    if (!C.party) return;
    var all = true;
    for (i in partyOthers()) if (!C.pRematch[i]) all = false;
    if (C.rematchMe && all) M_Stickers.startRematch();
    else if (C.screenName == "results" && C.resultsShown && C.statusText != null)
    {
      var n = 0;
      for (i in partyOthers()) if (C.pRematch[i]) n++;
      C.statusText.text = C.resultsBody + "\n\n" + n + "/" + partyOthers().length + " want to play again";
    }
  }

  public function partyGotLeft(msg:Dynamic):Void
  @:privateAccess
  {
    if (!C.party) return;
    var s = Std.int(msg.slot);
    if (s < 0 || s >= C.partyN) return;
    var wasPicker = s == partyPicker();
    C.pLeft[s] = true;
    partyRecalc();
    if (C.onlineState != null && FlxG.state == C.onlineState) M_Chat.putToast(msg.name + " left the party");
    if (C.inMatch) M_Owner.tryStart();
    partyCheckPickOk();
    if (C.screenName == "results") partyCheckRematch();
    // the picker left before picking: next one picks
    if (wasPicker && C.pick == null && !C.inMatch && C.match.side == "bf" && (C.screenName == "wait"))
    {
      C.pickNote = "the picker left, u pick now!";
      C.pickNoteTime = 5;
      M_Songs.goPick();
    }
    else if (wasPicker && C.pick == null && !C.inMatch && C.screenName == "wait") M_Songs.waitStatus(C.match.opponent + " is picking a song...");
  }

  /** which players turn a note at this time is */
  public function slotForTime(t:Float):Int
  @:privateAccess
  {
    if (C.turnStarts.length == 0) return 0;
    var lo = 0;
    var hi = C.turnStarts.length - 1;
    var turn = 0;
    while (lo <= hi)
    {
      var mid = Std.int((lo + hi) / 2);
      if (C.turnStarts[mid] <= t + 1)
      {
        turn = mid;
        lo = mid + 1;
      }
      else hi = mid - 1;
    }
    return turn % C.partyN;
  }

  public function myDownscroll():Bool
  @:privateAccess
  {
    try
    {
      var pref:Dynamic = Type.resolveClass("funkin.Preferences");
      return pref.downscroll == true;
    }
    catch (e:Dynamic) {}
    return false;
  }

  /** split the chart: my turns -> my arrows, the rest -> opponent arrows or the 2 extra lanes (pc) */
  public function partySplit(event:Dynamic):Void
  @:privateAccess
  {
    // pc only: 4 lanes need arrows that scroll the other way on the other half of the screen
    (C.extrasOk = false);
    if (!FlxG.onMobile)
    {
      try
      {
        var v = PlayState.instance.playerStrumline.isDownscroll;
        C.extrasOk = (v : Dynamic) != null;
      }
      catch (e:Dynamic) {}
    }
    // who goes where: my row = me + one more, the other row = the extra lanes
    (C.laneOfSlot = []);
    for (i in 0...C.partyN) C.laneOfSlot.push(null);
    C.laneOfSlot[C.mySlot] = "me";
    var others:Array<Int> = [];
    for (i in 0...C.partyN) if (i != C.mySlot) others.push(i);
    var myRow = C.mySlot < 2 ? 0 : 1;
    var partner = -1;
    for (o in others) if ((o < 2 ? 0 : 1) == myRow) partner = o;
    if (partner < 0) partner = others[0];
    C.laneOfSlot[partner] = "opp";
    C.extraSlots = [];
    for (o in others)
    {
      if (o == partner) continue;
      if (C.extrasOk)
      {
        C.laneOfSlot[o] = C.extraSlots.length;
        C.extraSlots.push(o);
      }
      else C.laneOfSlot[o] = "opp";
    }
    C.extraNotes = [[], []];

    var src:Array<Dynamic> = [];
    for (n in (event.notes : Array<Dynamic>)) src.push(n);
    src.sort(function(a:Dynamic, b:Dynamic) return a.time < b.time ? -1 : (a.time > b.time ? 1 : 0));
    C.turnStarts = [];
    var lastSide = -1;
    var keep:Array<Dynamic> = [];
    for (n in src)
    {
      if (n.data < 0 || n.data > 7)
      {
        keep.push(n);
        continue;
      }
      var side = n.data < 4 ? 1 : 0;
      if (side != lastSide)
      {
        C.turnStarts.push(n.time);
        lastSide = side;
      }
      var slot = (C.turnStarts.length - 1) % C.partyN;
      var c = n.clone();
      var dir = n.data % 4;
      var lane:Dynamic = C.laneOfSlot[slot];
      if (lane == "me")
      {
        c.data = dir;
        keep.push(c);
      }
      else if (lane == "opp")
      {
        c.data = dir + 4;
        keep.push(c);
      }
      else
      {
        c.data = dir;
        C.extraNotes[Std.int(lane)].push(c);
      }
    }
    event.notes = keep;
  }

  /** at the countdown: put the arrows where they go, make the extra lanes + the character copies */
  public function partySetup(play:Dynamic):Void
  @:privateAccess
  {
    C.extraLanes = [];
    C.partyChars = [null, null, null, null];
    C.singByUs = false;
    // arrows (pc): me + my row partner on my side of the screen, the other 2 on the other side
    if (!FlxG.onMobile)
    {
      try
      {
        var L = Math.min(play.opponentStrumline.x, play.playerStrumline.x);
        var R = Math.max(play.opponentStrumline.x, play.playerStrumline.x);
        play.playerStrumline.x = C.mySlot % 2 == 0 ? L : R;
        play.opponentStrumline.x = C.mySlot % 2 == 0 ? R : L;
        if (C.extrasOk && C.extraSlots.length > 0)
        {
          var cls:Dynamic = Type.resolveClass("funkin.play.notes.Strumline");
          var down = myDownscroll();
          var h:Float = play.playerStrumline.height;
          var otherY:Float = down ? 24 : FlxG.height - h - 24;
          var usedSides:Array<Float> = [];
          for (i in 0...C.extraSlots.length)
          {
            var s = C.extraSlots[i];
            var sl = Type.createInstance(cls, [play.playerStrumline.noteStyle, false]);
            sl.isDownscroll = !down;
            var x = s % 2 == 0 ? L : R;
            if (usedSides.indexOf(x) >= 0) x = x == L ? R : L;
            usedSides.push(x);
            sl.x = x;
            sl.y = otherY;
            sl.cameras = [play.camHUD];
            play.add(sl);
            sl.applyNoteData(C.extraNotes[i]);
            try
            {
              sl.fadeInArrows();
            }
            catch (e:Dynamic) {}
            C.extraLanes.push({sl: sl, slot: s});
            // who is this lane
            var tag = new FlxText(x, down ? otherY + h + 4 : otherY - 30, 448, C.partyNames[s], 22);
            tag.setFormat(M_Screens.digitFont(), 22, 0xFFFFFFFF, "center", FlxTextBorderStyle.OUTLINE, 0xFF000000);
            tag.borderSize = 2;
            tag.cameras = [play.camHUD];
            play.add(tag);
          }
        }
      }
      catch (e:Dynamic)
      {
        trace("FNFOnline: party lanes failed: " + e);
        C.extraLanes = [];
      }
    }
    // characters: dad = P1, bf = P2, a copy of dad (down left) = P3, a copy of bf (down right) = P4
    try
    {
      var stage = play.currentStage;
      var dad = stage.getDad();
      var bf = stage.getBoyfriend();
      C.partyChars[0] = dad;
      C.partyChars[1] = bf;
      var parser:Dynamic = Type.resolveClass("funkin.play.character.CharacterDataParser");
      if (C.partyN >= 3 && dad != null)
      {
        var c = parser.fetchCharacter(dad.characterId);
        if (c != null)
        {
          c.x = dad.x - 170;
          c.y = dad.y + 110;
          c.zIndex = dad.zIndex + 5;
          try
          {
            c.scrollFactor.set(dad.scrollFactor.x, dad.scrollFactor.y);
          }
          catch (e:Dynamic) {}
          stage.add(c);
          C.partyChars[2] = c;
        }
      }
      if (C.partyN >= 4 && bf != null)
      {
        var c = parser.fetchCharacter(bf.characterId);
        if (c != null)
        {
          c.x = bf.x + 170;
          c.y = bf.y + 110;
          c.zIndex = bf.zIndex + 5;
          try
          {
            c.scrollFactor.set(bf.scrollFactor.x, bf.scrollFactor.y);
          }
          catch (e:Dynamic) {}
          stage.add(c);
          C.partyChars[3] = c;
        }
      }
      try
      {
        stage.refresh();
      }
      catch (e:Dynamic) {}
      // stop the normal singing, we make whoevers turn it is sing
      var other = Type.createEnum(Type.resolveEnum("funkin.play.character.CharacterType"), "OTHER");
      if (other != null && dad != null && bf != null)
      {
        dad.characterType = other;
        bf.characterType = other;
        C.singByUs = true;
      }
    }
    catch (e:Dynamic)
    {
      trace("FNFOnline: party characters failed: " + e);
    }
  }

  public function partySing(slot:Int, dir:Int, miss:Bool):Void
  @:privateAccess
  {
    if (!C.singByUs || slot < 0 || slot > 3) return;
    var c = C.partyChars[slot];
    if (c == null) c = C.partyChars[slot % 2]; // 3 players: P3 has a copy, P4 doesnt exist
    if (c == null) return;
    try
    {
      c.playSingAnimation(dir, miss);
      C.lastSing[slot] = Conductor.instance.songPosition;
    }
    catch (e:Dynamic) {}
  }

  /** extra lanes: hit their notes on time (those players see their own score) */
  public function updatePartyLanes(play:Dynamic):Void
  @:privateAccess
  {
    if (C.extraLanes.length == 0) return;
    var pos:Float = Conductor.instance.songPosition;
    for (lane in C.extraLanes)
    {
      try
      {
        var members:Array<Dynamic> = lane.sl.notes.members;
        for (note in members)
        {
          if (note == null || !note.alive || note.hasBeenHit) continue;
          if (note.strumTime <= pos)
          {
            lane.sl.hitNote(note, true);
            partySing(lane.slot, note.direction, false);
          }
        }
      }
      catch (e:Dynamic) {}
    }
  }

  /** copies dont get the beat by themselves */
  public function partyBeat():Void
  @:privateAccess
  {
    if (!C.party || !C.inMatch) return;
    var pos:Float = 0;
    try
    {
      pos = Conductor.instance.songPosition;
    }
    catch (e:Dynamic) {}
    for (i in 2...4)
    {
      var c = C.partyChars[i];
      if (c == null) continue;
      try
      {
        var anim:String = c.getCurrentAnimation();
        var singing = anim != null && anim.indexOf("sing") == 0;
        if (!singing || pos - C.lastSing[i] > 600) c.dance(true);
      }
      catch (e:Dynamic) {}
    }
    // the originals sing by us too, put them back to idle the same way
    if (C.singByUs)
    {
      for (i in 0...2)
      {
        var c = C.partyChars[i];
        if (c == null) continue;
        try
        {
          var anim:String = c.getCurrentAnimation();
          if (anim != null && anim.indexOf("sing") == 0 && pos - C.lastSing[i] > 600) c.dance(true);
        }
        catch (e:Dynamic) {}
      }
    }
  }

  public function partyVsText():String
  @:privateAccess
  {
    var rows:Array<Dynamic> = [];
    for (i in 0...C.partyN)
    {
      var sc = i == C.mySlot ? M_Owner.myScore() : C.pScore[i];
      rows.push({n: i == C.mySlot ? "YOU" : C.partyNames[i], s: sc, left: C.pLeft[i] && i != C.mySlot});
    }
    rows.sort(function(a:Dynamic, b:Dynamic) return Std.int(b.s - a.s));
    var parts:Array<Dynamic> = [];
    for (r in rows) parts.push(r.n + " " + (r.left ? "LEFT" : "" + r.s));
    return parts.join("   ");
  }

  public function partyResultsBody():String
  @:privateAccess
  {
    var rows:Array<Dynamic> = [];
    for (i in 0...C.partyN)
    {
      var sc = i == C.mySlot ? C.finalScore : C.pScore[i];
      var ms = i == C.mySlot ? C.finalMisses : C.pMiss[i];
      rows.push({n: i == C.mySlot ? "you" : C.partyNames[i], s: sc, m: ms, left: C.pLeft[i] && i != C.mySlot});
    }
    rows.sort(function(a:Dynamic, b:Dynamic) return Std.int(b.s - a.s));
    var out = "";
    var place = 1;
    for (r in rows) out += (place++) + ". " + r.n + ": " + (r.left ? "left" : r.s + "  (" + r.m + " misses)") + "\n";
    return out;
  }

  /** puts a picture on a sprite. frames > 1 = its a sheet of frames, play it on a loop */
  public function applyPicture(spr:Dynamic, g:Dynamic, frames:Int, fps:Int):Void
  @:privateAccess
  {
    if (frames > 1)
    {
      spr.loadGraphic(g, true, C.FRAME_SIDE, C.FRAME_SIDE);
      var order:Array<Int> = [];
      for (i in 0...frames) order.push(i);
      spr.animation.add("gif", order, fps, true);
      spr.animation.play("gif");
    }
    else spr.loadGraphic(g);
  }

  /** [frames, fps] of my own custom picture, [0, 0] = not moving */
  public function myAnim():Array<Int>
  @:privateAccess
  {
    M_Network.getName();
    if (C.save.data.customPfpFrames == null || C.save.data.customPfpFps == null) return [0, 0];
    return [Std.int(C.save.data.customPfpFrames), Std.int(C.save.data.customPfpFps)];
  }

  /** [frames, fps] from a server id like custom-xxxx-a20f12, [0, 0] = not moving, null = bad id ending */
  public function idAnim(id:String):Array<Int>
  @:privateAccess
  {
    if (id.length == 31) return [0, 0];
    if (id.length < 35 || id.substr(31, 2) != "-a") return null;
    var parts = id.substr(33).split("f");
    if (parts.length != 2) return null;
    for (part in parts)
    {
      if (part.length < 1 || part.length > 2) return null;
      for (i in 0...part.length) if ("0123456789".indexOf(part.charAt(i)) < 0) return null;
    }
    var n = Std.parseInt(parts[0]);
    var fps = Std.parseInt(parts[1]);
    if (n < 2 || n > 20 || fps < 1 || fps > 30) return null;
    return [n, fps];
  }

  /** the picture files are called profilePicture-NAME.png */
  public function pfpKey(id:String):String
  @:privateAccess
  {
    return "online/pfp/profilePicture-" + id;
  }

  /** puts profile picture `id` into the sprite: the custom one, a picture from the list, or a gray square */
  public function loadPfpInto(spr:Dynamic, id:String):Bool
  @:privateAccess
  {
    if (id == "custom")
    {
      var g = getCustomPfp();
      if (g != null)
      {
        try
        {
          var mine = myAnim();
          applyPicture(spr, g, mine[0], mine[1]);
          return true;
        }
        catch (e:Dynamic) {}
      }
      id = "default1";
    }
    if (isRemotePfp(id))
    {
      var rg = getRemotePfp(id);
      if (rg != null)
      {
        try
        {
          var anim = idAnim(id);
          applyPicture(spr, rg, anim[0], anim[1]);
          return true;
        }
        catch (e:Dynamic) {}
      }
      // show the default for now, swap it when the download is done
      C.pfpWaiting.push({id: id, spr: spr});
      while (C.pfpWaiting.length > 100) C.pfpWaiting.shift();
      downloadPfp(id);
      id = "default1";
    }
    if (C.PFP_LIST.indexOf(id) < 0) id = "default1";
    if (M_Screens.safeLoad(spr, pfpKey(id))) return true;
    spr.makeGraphic(64, 64, 0xFF4F6B73);
    return false;
  }

  /** ids the server makes: "custom-" + 24 hex characters (checked strictly, its used as a file name) */
  public function isRemotePfp(id:String):Bool
  @:privateAccess
  {
    if (id == null || id.length < 31 || id.indexOf("custom-") != 0) return false;
    for (i in 7...31) if ("0123456789abcdef".indexOf(id.charAt(i)) < 0) return false;
    return idAnim(id) != null;
  }

  public function pfpCacheFile(id:String):String
  @:privateAccess
  {
    return "mods/FNFOnline/pfpcache-" + id + ".img";
  }

  /** from memory or the saved copy, null if it still needs downloading */
  public function getRemotePfp(id:String):Dynamic
  @:privateAccess
  {
    for (r in C.remotePfps) if (r.id == id) return r.g;
    try
    {
      var rel = pfpCacheFile(id);
      if (!FileUtil.fileExists(rel)) return null;
      var g = makeCustomGraphic(FileUtil.sanitizePath(rel));
      if (g != null) C.remotePfps.push({id: id, g: g});
      else removeFile(rel); // a broken saved copy would block this picture forever (files are never rewritten)
      return g;
    }
    catch (e:Dynamic) {}
    return null;
  }

  public function downloadPfp(id:String):Void
  @:privateAccess
  {
    if (C.pfpBusy.indexOf(id) >= 0) return;
    for (f in C.pfpFailed) if (f.id == id && FlxG.game.ticks - f.at < 30000) return; // try again later
    C.pfpBusy.push(id);
    var failed = function() {
      C.pfpBusy.remove(id);
      C.pfpFailed.push({id: id, at: FlxG.game.ticks});
    };
    M_Songs.getJson(M_Network.serverUrl("/pfp?id=" + id), function(res:Dynamic) {
      try
      {
        if (res == null || res.ok != true || res.data == null)
        {
          failed();
          return;
        }
        FileUtil.createDirIfNotExists("mods/FNFOnline");
        if (!FileUtil.fileExists(pfpCacheFile(id))) FileUtil.writeBytesToPath(pfpCacheFile(id), Base64.decode("" + res.data));
        var g = getRemotePfp(id);
        if (g == null)
        {
          failed();
          return;
        }
        C.pfpBusy.remove(id);
        showDownloadedPfp(id, g);
      }
      catch (e:Dynamic)
      {
        trace("FNFOnline: couldnt get a profile picture: " + e);
        failed();
      }
    }, failed);
  }

  public function showDownloadedPfp(id:String, g:Dynamic):Void
  @:privateAccess
  {
    var still:Array<Dynamic> = [];
    for (w in C.pfpWaiting)
    {
      if (w.id != id)
      {
        still.push(w);
        continue;
      }
      try
      {
        var spr = w.spr;
        // skip sprites from screens that are already gone
        if (spr.exists && spr.scale != null && spr.graphic != null)
        {
          var wide:Float = spr.width;
          var tall:Float = spr.height;
          var anim = idAnim(id);
          applyPicture(spr, g, anim[0], anim[1]);
          spr.setGraphicSize(Std.int(wide), Std.int(tall));
          spr.updateHitbox();
        }
      }
      catch (e:Dynamic) {}
    }
    C.pfpWaiting = still;
  }

  /** send my custom picture to the server so everyone can see it */
  public function uploadCustomPfp():Void
  @:privateAccess
  {
    if (!M_Network.isLoggedIn() || myPfp() != "custom") return;
    var who = M_Network.getName();
    try
    {
      var path = customPfpPath();
      if (path == "" || !FileUtil.fileExists(path)) path = customPfpOpenPath();
      var bytes = FileUtil.readBytesFromPath(path);
      C.pfpUploadedAs = who;
      var anim = myAnim();
      M_Network.postJson(M_Network.serverUrl("/pfp"), {name: who, token: M_Network.getToken(), data: Base64.encode(bytes), frames: anim[0], fps: anim[1]}, function(res:Dynamic) {
        if (res.ok == true)
        {
          if (C.screenName == "profile" && C.profStatus != null) C.profStatus.text = "uploaded! others can see ur picture now";
        }
        else
        {
          C.pfpUploadedAs = "";
          pfpUploadFailed("" + res.error);
        }
      }, function() {
        C.pfpUploadedAs = "";
        pfpUploadFailed("no connection, or the server needs updating");
      }, 60000);
    }
    catch (e:Dynamic)
    {
      pfpUploadFailed("" + e);
    }
  }

  public function pfpUploadFailed(why:String):Void
  @:privateAccess
  {
    trace("FNFOnline: picture upload failed: " + why);
    if (C.screenName == "profile" && C.profStatus != null) C.profStatus.text = "couldnt upload: " + why;
  }

  public function customPfpPath():String
  @:privateAccess
  {
    M_Network.getName();
    var f:String = C.save.data.customPfpFile != null ? "" + C.save.data.customPfpFile : "";
    return f == "" ? "" : "mods/FNFOnline/" + f;
  }

  /** where to open the custom picture from: our copy in the mod folder, or (if it couldn't be saved) where it was picked */
  public function customPfpOpenPath():String
  @:privateAccess
  {
    var rel = customPfpPath();
    try
    {
      if (rel != "" && FileUtil.fileExists(rel)) return FileUtil.sanitizePath(rel);
    }
    catch (e:Dynamic) {}
    M_Network.getName();
    return C.save.data.customPfpAbs != null ? "" + C.save.data.customPfpAbs : "";
  }

  public function hasCustomPfp():Bool
  @:privateAccess
  {
    return getCustomPfp() != null;
  }

  /** the custom picture, read from its file the first time it's needed */
  public function getCustomPfp():Dynamic
  @:privateAccess
  {
    if (C.customPfpGraphic != null) return C.customPfpGraphic;
    if (C.customPfpTried) return null;
    C.customPfpTried = true;
    var path = customPfpOpenPath();
    if (path == "") return null;
    try
    {
      C.customPfpGraphic = makeCustomGraphic(path);
    }
    catch (e:Dynamic)
    {
      trace("FNFOnline: custom picture failed: " + e);
      C.customPfpGraphic = null;
    }
    return C.customPfpGraphic;
  }

  /**
   * Opens a picture file as a graphic. BitmapData.fromBytes can't be used from a script: it wants OpenFL's own
   * ByteArray type, and the plain bytes a script has don't get converted, so every picture "failed to open".
   * fromFile takes a plain path, so the file is opened from where it is on the device.
   */
  public function makeCustomGraphic(path:String):Dynamic
  @:privateAccess
  {
    if (path == null || path == "") return null;
    var bmp:Dynamic = null;
    try
    {
      bmp = BitmapData.fromFile(path);
    }
    catch (e:Dynamic)
    {
      trace("FNFOnline: couldn't open " + path + ": " + e);
      bmp = null;
    }
    if (bmp == null || bmp.width <= 0) return null;
    var g = FlxG.bitmap.add(bmp, true, "fnfonline-custom-pfp-" + Std.int(Math.random() * 1000000));
    if (g != null)
    {
      g.persist = true;
      g.destroyOnNoUse = false;
    }
    return g;
  }

  /** CUSTOM PICTURE button: pick a png / jpeg (max 1 MB, max 1500x1500), keep a copy in the mod folder */
  public function pickCustomPfp():Void
  @:privateAccess
  {
    if (C.pickingPfp) return;
    C.pickingPfp = true;
    // a NORMAL sound here (not uiSound's persistent one): the file picker sends the game to the background right
    // after, and a persistent sound starting at that moment is the only thing that changed since importing worked
    FunkinSound.playOnce(Paths.sound("confirmMenu"));
    // a picture dropped into the mod folder wins: no file picker needed (for phones where the picker won't open)
    if (loadDroppedPfp()) return;
    if (C.profStatus != null) C.profStatus.text = "pick a picture (png / jpg max 1 MB, gif / webp max 5 MB)";
    // straight from the tap, like 1.1.6 (opening it from a timer a moment later didn't open it at all)
    openPfpPicker();
  }

  /**
   * The no-picker way: a file called mypicture.png / .jpg / .jpeg in the mod's folder (copied there with the phone's
   * file manager). If it's there it's imported like a picked file (same 1 MB / 1500x1500 checks), then renamed so
   * the next tap opens the picker again. Returns true if it found one.
   */
  public function loadDroppedPfp():Bool
  @:privateAccess
  {
    for (ext in ["png", "jpg", "jpeg", "gif", "webp", "PNG", "JPG", "JPEG", "GIF", "WEBP"])
    {
      var rel = "mods/FNFOnline/mypicture." + ext;
      try
      {
        if (!FileUtil.fileExists(rel)) continue;
        var bytes = FileUtil.readBytesFromPath(rel);
        C.pickingPfp = false;
        var before = customPfpPath();
        gotCustomPfpFile({bytes: bytes, name: "mypicture." + ext.toLowerCase(), fullPath: FileUtil.sanitizePath(rel)});
        // used: remove it so the next tap opens the picker again, but ONLY if the mod saved its own copy
        // (if this phone doesn't let mods save files, the picture is loaded from mypicture itself, so it stays)
        try
        {
          var kept = customPfpPath();
          if (kept != "" && kept != before && FileUtil.fileExists(kept)) FileUtil.deleteFile(rel);
        }
        catch (e:Dynamic) {}
        return true;
      }
      catch (e:Dynamic)
      {
        trace("FNFOnline: mypicture failed: " + e);
      }
    }
    return false;
  }

  public function openPfpPicker():Void
  @:privateAccess
  {
    try
    {
      FileUtil.browseForFile("Pick a profile picture", null, function(file:Dynamic) {
        C.pickingPfp = false;
        gotCustomPfpFile(file);
      }, function() {
        C.pickingPfp = false;
        if (C.profStatus != null) C.profStatus.text = "picker didn't open? put ur picture in mods/FNFOnline as mypicture.png (or .jpg .gif .webp) and tap again";
      });
    }
    catch (e:Dynamic)
    {
      C.pickingPfp = false;
      trace("FNFOnline: file picker failed: " + e);
      if (C.profStatus != null) C.profStatus.text = "file picker failed: " + e;
    }
  }

  public function gotCustomPfpFile(file:Dynamic):Void
  @:privateAccess
  {
    try
    {
      var bytes = file != null ? file.bytes : null;
      if (bytes == null && file != null && file.fullPath != null) bytes = FileUtil.readBytesFromPath("" + file.fullPath);
      if (bytes == null)
      {
        pfpError("couldn't read that file");
        return;
      }
      // the game cant open gif / webp itself: the server turns them into png, then we carry on with that
      var head:String = Base64.encode(bytes).substr(0, 6);
      if (head == "R0lGOD" || head.indexOf("UklGR") == 0)
      {
        if (bytes.length > C.CUSTOM_ANIM_MAX_BYTES) pfpError("too big! gif / webp max is 5 MB");
        else convertPfp(bytes);
        return;
      }
      if (bytes.length > C.CUSTOM_PFP_MAX_BYTES)
      {
        pfpError("too big! " + Math.ceil(bytes.length / 1024) + " KB, max is 1 MB (1024 KB)");
        return;
      }
      // phones often hand over a file name without an extension, so the picture itself decides:
      // if it opens as a picture, it's fine
      var fname:String = file.name != null ? ("" + file.name).toLowerCase() : "";
      var ext:String = fname.indexOf(".") >= 0 ? fname.substr(fname.lastIndexOf(".") + 1) : "";
      if (ext == "jpeg") ext = "jpg";
      if (ext != "png" && ext != "jpg") ext = "img";
      // 1. open it where the picker found it (no saving needed for that)
      var step = "opening it";
      var picked:String = file.fullPath != null ? "" + file.fullPath : "";
      var g = makeCustomGraphic(picked);
      // 2. keep a copy in the mod folder so it's still there next time (a new name each time: the game won't write
      //    over a file that already exists). Some phones don't let mods save files: then it's used from where it was.
      var name = "custompfp-" + Std.int(Math.random() * 1000000000) + "." + ext;
      var rel = "mods/FNFOnline/" + name;
      var copied = false;
      try
      {
        step = "saving a copy";
        FileUtil.createDirIfNotExists("mods/FNFOnline");
        FileUtil.writeBytesToPath(rel, bytes);
        copied = FileUtil.fileExists(rel);
      }
      catch (e:Dynamic)
      {
        trace("FNFOnline: couldn't save a copy of the picture: " + e);
      }
      // 3. the picker's file didn't open: try the copy
      if (g == null && copied) g = makeCustomGraphic(FileUtil.sanitizePath(rel));
      if (g == null)
      {
        if (copied) removeFile(rel);
        pfpError("couldn't open that as a picture (" + Math.ceil(bytes.length / 1024) + " KB" + (copied ? "" : ", no copy saved") + ")");
        return;
      }
      var size = [Std.int(g.width), Std.int(g.height)];
      if (size[0] > C.CUSTOM_PFP_MAX_SIDE || size[1] > C.CUSTOM_PFP_MAX_SIDE)
      {
        try
        {
          FlxG.bitmap.remove(g);
        }
        catch (e:Dynamic) {}
        if (copied) removeFile(rel);
        pfpError("too big! " + size[0] + "x" + size[1] + ", max is 1500x1500");
        return;
      }
      var old = customPfpPath();
      if (old != "" && copied) removeFile(old);
      M_Network.getName();
      C.save.data.customPfpFile = copied ? name : "";
      C.save.data.customPfpAbs = picked;
      var moving:Bool = file.frames != null && file.frames > 1;
      C.save.data.customPfpFrames = moving ? file.frames : 0;
      C.save.data.customPfpFps = moving ? file.fps : 0;
      C.save.flush();
      C.customPfpGraphic = g;
      C.customPfpTried = true;
      C.pfpUploadedAs = ""; // new picture = needs uploading
      (C.profPendingPfp = "custom");
      M_Colors.swapProfileIcon();
      FunkinSound.playOnce(Paths.sound("confirmMenu"));
      if (C.profStatus != null) C.profStatus.text = (moving ? "moving picture ready (" + file.frames + " frames)" : "custom picture ready (" + size[0] + "x" + size[1] + ")") + ", press SAVE to keep it";
      refreshSaveBtn();
    }
    catch (e:Dynamic)
    {
      trace("FNFOnline: custom picture failed: " + e);
      pfpError("couldn't use that picture: " + e); // the reason, so it can be fixed
    }
  }

  public function convertPfp(bytes:Dynamic):Void
  @:privateAccess
  {
    if (!M_Network.isLoggedIn())
    {
      pfpError("log in first to use gif / webp");
      return;
    }
    if (C.convertingPfp) return;
    C.convertingPfp = true;
    if (C.profStatus != null) C.profStatus.text = "converting picture...";
    var failed = function(why:String) {
      C.convertingPfp = false;
      pfpError("couldnt convert: " + why);
    };
    M_Network.postJson(M_Network.serverUrl("/pfpconvert"), {name: M_Network.getName(), token: M_Network.getToken(), data: Base64.encode(bytes)}, function(res:Dynamic) {
      if (res.ok != true)
      {
        failed("" + res.error);
        return;
      }
      C.convertingPfp = false;
      // left the profile screen while waiting = forget it
      if (C.screenName != "profile") return;
      var n:Int = res.frames != null ? Std.int(res.frames) : 0;
      var fps:Int = res.fps != null ? Std.int(res.fps) : 0;
      gotCustomPfpFile({bytes: Base64.decode("" + res.data), name: "converted.png", frames: n, fps: fps});
    }, function() {
      failed("no connection, or the server needs updating");
    }, 60000);
  }

  public function removeFile(path:String):Void
  @:privateAccess
  {
    try
    {
      if (FileUtil.fileExists(path)) FileUtil.deleteFile(path);
    }
    catch (e:Dynamic) {}
  }

  public function pfpError(msg:String):Void
  @:privateAccess
  {
    M_Screens.uiSound("cancelMenu", 1.0);
    if (C.profStatus != null) C.profStatus.text = msg;
  }

  /** the pictures the arrows go through (+ the custom one if there is one) */
  public function pfpCycle():Array<String>
  @:privateAccess
  {
    var list = C.PFP_LIST.copy();
    if (hasCustomPfp()) list.push("custom");
    return list;
  }

  /** the picture on the profile screen: the one being tried, or the saved one */
  public function shownPfp():String
  @:privateAccess
  {
    return C.profPendingPfp != null ? C.profPendingPfp : myPfp();
  }

  public function profileUnsaved():Bool
  @:privateAccess
  {
    return (C.profPendingPfp != null && (C.profPendingPfp != myPfp() || (C.profPendingPfp == "custom" && C.pfpUploadedAs == ""))) || (C.bgPreview >= 0 && C.bgPreview != M_Colors.savedBgIndex());
  }

  public function refreshSaveBtn():Void
  @:privateAccess
  {
    if (C.profSaveBtn == null) return;
    var dirty = profileUnsaved();
    C.profSaveBtn.text = dirty ? "SAVE" : "SAVED";
    C.profSaveBox.color = dirty ? 0xFFFFFFFF : 0xFF8A8A8A;
    C.profSaveBtn.alpha = dirty ? 1 : 0.6;
  }

  public function saveProfileChanges():Void
  @:privateAccess
  {
    if (!profileUnsaved())
    {
      M_Screens.uiSound("cancelMenu", 1.0);
      if (C.profStatus != null) C.profStatus.text = "nothing to save";
      return;
    }
    if (C.profPendingPfp != null && (C.profPendingPfp != myPfp() || C.profPendingPfp == "custom")) M_Colors.setPfp(C.profPendingPfp);
    if (C.bgPreview >= 0)
    {
      M_Network.getName();
      C.save.data.bgColor = C.bgPreview;
      C.save.flush();
    }
    C.profPendingPfp = null;
    C.bgPreview = -1;
    M_Screens.uiSound("confirmMenu", 1.0);
    if (C.profStatus != null) C.profStatus.text = myPfp() == "custom" ? "saved! uploading picture..." : "saved!";
    refreshSaveBtn();
    M_Colors.refreshProfile();
  }

  /** leaving the profile without SAVE: back to what was saved */
  public function dropProfileChanges():Void
  @:privateAccess
  {
    C.profPendingPfp = null;
    C.bgPreview = -1;
  }

  public function myPfp():String
  @:privateAccess
  {
    M_Network.getName();
    var p:String = C.save.data.pfp != null ? "" + C.save.data.pfp : "default1";
    if (p == "bf") p = "boyfriend";
    if (p == "gf") p = "girlfriend";
    if (p == "custom") return hasCustomPfp() ? "custom" : "default1";
    if (C.PFP_LIST.indexOf(p) < 0) p = "default1";
    return p;
  }

  /** a profile picture sized to fit inside the frame */
  public function makePfp(id:String, frameX:Float, frameY:Float, size:Float):Dynamic
  @:privateAccess
  {
    var pic = new FlxSprite();
    loadPfpInto(pic, id);
    pic.antialiasing = true;
    // the frame's see-through window is 12.5% .. 87.5%: the picture tucks a bit under the frame's edge
    pic.setGraphicSize(Std.int(size * 0.77), Std.int(size * 0.77));
    pic.updateHitbox();
    pic.x = frameX + size * 0.115;
    pic.y = frameY + size * 0.115;
    return pic;
  }

  public function putFrame(x:Float, y:Float, size:Float, pfp:String):Array<Dynamic>
  @:privateAccess
  {
    var fr = new FlxSprite();
    if (!M_Screens.safeLoad(fr, "online/frame"))
    {
      // stand-in frame so the profile still opens
      fr.makeGraphic(Std.int(size), Std.int(size), 0x00000000, true);
      FlxSpriteUtil.drawRect(fr, 0, 0, size, size, 0x00000000, {thickness: Math.max(6, size * 0.06), color: 0xFF000000});
    }
    fr.setGraphicSize(Std.int(size), Std.int(size));
    fr.updateHitbox();
    fr.antialiasing = true;
    fr.x = x;
    fr.y = y;
    var ic = makePfp(pfp, x, y, size);
    C.onlineState.add(ic);
    C.onlineState.add(fr);
    return [fr, ic];
  }
}
