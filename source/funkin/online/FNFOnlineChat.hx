package funkin.online;

import flixel.FlxG;
import flixel.FlxCamera;
import flixel.FlxSprite;
import flixel.text.FlxText;
import flixel.tweens.FlxTween;
import flixel.tweens.FlxEase;
import flixel.util.FlxSave;
import flixel.util.FlxSpriteUtil;
import flixel.util.FlxAxes;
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

// DEVICE, CHAT, AFTER A MATCH
//
// getDevice() = pc / iphone / android
// buildChat() = global chat + friend chat screen
// CHAT_LANGS = chat languages (en, es, ru)
// sendChat() = sends a message
// openCard() = the popup when u tap someones name (add friend / report)
//
// sections in here: results, modes, device, chat

class FNFOnlineChat
{
  public function new() {}

  // links to the main file (C = all the shared variables) and the other parts
  public var C:FNFOnline = null;
  public var M_Network:FNFOnlineNetwork = null;
  public var M_Profile:FNFOnlineProfile = null;
  public var M_Screens:FNFOnlineScreens = null;
  public var M_Screens2:FNFOnlineScreens2 = null;
  public var M_Screens3:FNFOnlineScreens3 = null;
  public var M_Songs:FNFOnlineSongs = null;
  public var M_Spectate:FNFOnlineSpectate = null;
  public var M_Stickers:FNFOnlineStickers = null;

  /** the main file calls this when the mod loads */
  public function linkUp():Void
  @:privateAccess
  {
    C = FNFOnline.instance;
    M_Network = C.M_Network;
    M_Profile = C.M_Profile;
    M_Screens = C.M_Screens;
    M_Screens2 = C.M_Screens2;
    M_Screens3 = C.M_Screens3;
    M_Songs = C.M_Songs;
    M_Spectate = C.M_Spectate;
    M_Stickers = C.M_Stickers;
  }


  public function gotRound(msg:Dynamic):Void
  @:privateAccess
  {
    C.lastRound = msg;
    if (msg.change != null)
    {
      var ch:Int = Std.int(msg.change);
      C.rankLine = "rank: " + msg.rank + " " + msg.rating + " (" + (ch >= 0 ? "+" : "") + ch + ")";
    }
    if (C.screenName == "results" && C.resultsShown) applyRound();
  }

  public function gotRankUpdate(msg:Dynamic):Void
  @:privateAccess
  {
    var ch:Int = Std.int(msg.change);
    C.rankLine = "rank: " + msg.rank + " " + msg.rating + " (" + (ch >= 0 ? "+" : "") + ch + ")";
    if (C.screenName == "results" && C.resultsShown && C.statusText != null) C.statusText.text = C.resultsBody + "\n\n" + C.rankLine;
    else if (msg.won == false) (C.noticeMsg = (C.noticeMsg != "" ? C.noticeMsg + "\n" : "") + "u left a ranked match. " + C.rankLine);
  }

  /** the server says how the round went + the best of 3 score */
  public function applyRound():Void
  @:privateAccess
  {
    var r = C.lastRound;
    if (r == null || C.statusText == null || C.resultsTitle == null) return;
    var series = C.match.bestOf == 1 ? "" : "best of 3:  you " + r.me + " - " + r.them + " " + C.match.opponent;
    if (r.over != true)
    {
      var t = r.won == true ? "ROUND WON" : (r.won == false ? "ROUND LOST" : "ROUND TIED");
      C.resultsTitle.text = t;
      M_Stickers.colorResultsTitle(t);
      C.resultsBody = C.resultsBody + (C.resultsBody != "" ? "\n\n" : "") + series;
      C.canRematch = false;
      if (C.rematchBtn != null) C.rematchBtn.visible = false;
      if (C.rematchBox != null) C.rematchBox.visible = false;
      C.nextRoundTime = 6;
      C.statusText.text = C.resultsBody + "\nnext round in 6...";
    }
    else
    {
      var t = r.seriesWon == true ? "YOU WON THE MATCH" : (r.seriesWon == false ? "YOU LOST THE MATCH" : "MATCH TIED");
      if (C.match.bestOf == 1) t = r.seriesWon == true ? "YOU WIN" : (r.seriesWon == false ? "YOU LOSE" : "TIE");
      C.resultsTitle.text = t;
      M_Stickers.colorResultsTitle(t);
      FunkinSound.playOnce(Paths.sound(r.seriesWon == false ? "cancelMenu" : "confirmMenu"));
      C.resultsBody = C.resultsBody + (C.resultsBody != "" ? "\n\n" : "") + series + (C.rankLine != "" ? "\n" + C.rankLine : "");
      C.statusText.text = C.resultsBody + (C.rematchOpp ? "\n\n" + C.match.opponent + " wants a rematch!" : "");
    }
  }

  public function myAcc():Float
  @:privateAccess
  {
    try
    {
      var tl = Highscore.tallies;
      var total = tl.sick + tl.good + tl.bad + tl.shit + tl.missed;
      if (total <= 0) return 100;
      var pts = tl.sick + tl.good * 0.75 + tl.bad * 0.4 + tl.shit * 0.15;
      return Math.round(pts / total * 1000) / 10;
    }
    catch (e:Dynamic) {}
    return 0;
  }

  public function myCombo():Int
  @:privateAccess
  {
    try
    {
      return Highscore.tallies.combo;
    }
    catch (e:Dynamic) {}
    return 0;
  }

  /** " [VIP]" if the owner gave them a badge */
  public function badgeTag(p:Dynamic):String
  @:privateAccess
  {
    try
    {
      if (p != null && p.badge != null && ("" + p.badge) != "") return " [" + p.badge + "]";
    }
    catch (e:Dynamic) {}
    return "";
  }

  /** "GOLD 1180 | 12W 4L | 3 win streak" */
  public function profileLine(p:Dynamic):String
  @:privateAccess
  {
    if (p == null) return "";
    var line = p.rank + " " + p.rating + "  |  " + p.w + "W " + p.l + "L";
    if (p.streak != null && p.streak > 1) line += "  |  " + p.streak + " win streak";
    return line;
  }

  public function queueMode():String
  @:privateAccess
  {
    M_Network.getName();
    if (C.save.data.queueMode == "party") return "party";
    return C.save.data.queueMode == "normal" ? "normal" : "bo3";
  }

  public function wantMatchMods():Bool
  @:privateAccess
  {
    M_Network.getName();
    return C.save.data.matchMods == true;
  }

  /** what the server needs to put me in the queue */
  public function queueMsg():Dynamic
  @:privateAccess
  {
    if (queueMode() == "party") return {t: "queue", party: true, mode: "normal"};
    return {t: "queue", mode: queueMode(), matchMods: wantMatchMods(), mods: myModKeys()};
  }

  public function myModKeys():Array<String>
  @:privateAccess
  {
    if (C.modKeyCache != null) return C.modKeyCache;
    var out:Array<String> = [];
    for (f in M_Songs.modFolders())
    {
      if (!isSongMod(f)) continue;
      var t = "" + f.dir;
      try
      {
        var meta = FileUtil.readJSONFromPath(f.path + "/_polymod_meta.json");
        if (meta != null && meta.title != null) t = "" + meta.title;
      }
      catch (e:Dynamic) {}
      var k = M_Songs.simpleName(t);
      if (k != "" && k != "fnfonline" && k != "fnfonlineadmin" && out.indexOf(k) < 0) out.push(k);
    }
    C.modKeyCache = out;
    return out;
  }

  /** only mods with a data or songs folder count for matching (and never this mod) */
  public function isSongMod(f:Dynamic):Bool
  @:privateAccess
  {
    var dir = ("" + f.dir).toLowerCase();
    if (dir == "fnfonline" || dir == "fnfonlineadmin") return false;
    try
    {
      return FileUtil.directoryExists(f.path + "/data") || FileUtil.directoryExists(f.path + "/songs");
    }
    catch (e:Dynamic) {}
    return false;
  }

  public function buildMode():Void
  @:privateAccess
  {
    var title = M_Screens.bigText(0, 20, "RANKED");
    title.screenCenter(FlxAxes.X);
    C.onlineState.add(title);
    C.modeBoxes = [];
    var labels = ["NORMAL ROUND", "BEST OF THREE", "PARTY"];
    var cols = [C.COL_BLUE, C.COL_GREEN, C.COL_ORANGE];
    var btns:Array<Dynamic> = [];
    for (i in 0...3)
    {
      var box = M_Screens.styledBox(780, 100, cols[i], 8);
      box.screenCenter(FlxAxes.X);
      box.y = 115 + i * 115;
      C.onlineState.add(box);
      var t = M_Screens.bigText(0, 0, labels[i]);
      t.x = box.x + (box.width - t.width) / 2;
      t.y = box.y + (box.height - t.height) / 2;
      C.onlineState.add(t);
      C.modeBoxes.push(box);
      btns.push(t);
    }
    C.modeNormalBtn = btns[0];
    C.modeBo3Btn = btns[1];
    C.modePartyBtn = btns[2];
    C.modeDesc = M_Screens.makeText(115 + 3 * 115 + 6, "", 24);
    C.modeDesc.color = 0xFFFFD84A;
    C.onlineState.add(C.modeDesc);

    // checkbox
    (C.modeCheck = new FlxSprite(0, FlxG.height * 0.74));
    C.modeCheck.makeGraphic(44, 44, 0x00000000, true);
    C.modeCheckText = new FlxText(0, 0, 0, "Find people matching mods with me", 28);
    C.modeCheckText.setFormat(M_Screens.digitFont(), 28, 0xFFFFFFFF, "left", FlxTextBorderStyle.OUTLINE, 0xFF000000);
    C.modeCheckText.borderSize = 2;
    var total = 44 + 16 + C.modeCheckText.width;
    C.modeCheck.x = (FlxG.width - total) / 2;
    C.modeCheckText.x = C.modeCheck.x + 60;
    C.modeCheckText.y = C.modeCheck.y + (44 - C.modeCheckText.height) / 2;
    C.onlineState.add(C.modeCheck);
    C.onlineState.add(C.modeCheckText);
    C.modeInfo = M_Screens.makeText(C.modeCheck.y + 56, "", 22);
    C.modeInfo.color = 0xFFAAAAAA;
    C.onlineState.add(C.modeInfo);
    refreshCheck();

    M_Screens.addBackButton();
    C.modeSel = queueMode() == "normal" ? 0 : (queueMode() == "party" ? 2 : 1);
    refreshModeSel();
  }

  public function refreshCheck():Void
  @:privateAccess
  {
    if (C.modeCheck == null) return;
    var on = wantMatchMods();
    FlxSpriteUtil.fill(C.modeCheck, 0x00000000);
    FlxSpriteUtil.drawRect(C.modeCheck, 2, 2, 40, 40, 0xFF222222, {thickness: 4, color: 0xFFFFFFFF});
    if (on) FlxSpriteUtil.drawRect(C.modeCheck, 11, 11, 22, 22, 0xFF7CFF7C);
    var n = myModKeys().length;
    C.modeInfo.text = on ? (n == 0 ? "u have no mods installed, add some first!" : "only finds people who have at least 1 of ur " + n + " mods.\nfreeplay only shows the mods u both have")
      : "u can match with anyone (u have " + n + " mods)";
  }

  public function refreshModeSel():Void
  @:privateAccess
  {
    var btns = [C.modeNormalBtn, C.modeBo3Btn, C.modePartyBtn];
    for (i in 0...3)
    {
      var on = i == C.modeSel;
      if (btns[i] != null) btns[i].alpha = on ? 1 : 0.6;
      if (i < C.modeBoxes.length)
      {
        C.modeBoxes[i].color = on ? 0xFFFFFFFF : 0xFF7A7A7A;
        C.modeBoxes[i].scale.set(on ? 1.03 : 1, on ? 1.03 : 1);
      }
    }
    if (C.modeDesc != null) C.modeDesc.text = C.MODE_DESCS[C.modeSel];
  }

  public function pickMode(mode:String):Void
  @:privateAccess
  {
    M_Network.getName();
    C.save.data.queueMode = mode;
    C.save.flush();
    M_Screens.uiSound("confirmMenu", 1.0);
    M_Screens2.goCharPick("search");
  }

  public function updateMode(elapsed:Float):Void
  @:privateAccess
  {
    if (M_Screens.backPressed())
    {
      M_Screens.uiSound("cancelMenu", 1.0);
      M_Network.goScreen("lobbies"); // ranked was opened from the lobby list
      return;
    }
    if (FlxG.keys.anyJustPressed([38, 87]))
    {
      C.modeSel = (C.modeSel + 2) % 3;
      M_Screens.uiSound("scrollMenu", 1.0);
      refreshModeSel();
    }
    else if (FlxG.keys.anyJustPressed([40, 83]))
    {
      C.modeSel = (C.modeSel + 1) % 3;
      M_Screens.uiSound("scrollMenu", 1.0);
      refreshModeSel();
    }
    if (M_Screens.clicked(C.modeCheck) || M_Screens.clicked(C.modeCheckText) || FlxG.keys.anyJustPressed([77])) // M
    {
      M_Network.getName();
      C.save.data.matchMods = !wantMatchMods();
      C.save.flush();
      M_Screens.uiSound("scrollMenu", 1.0);
      refreshCheck();
      return;
    }
    if (M_Screens.clicked(C.modeNormalBtn) || (C.modeBoxes.length > 0 && M_Screens.clicked(C.modeBoxes[0]))) pickMode("normal");
    else if (M_Screens.clicked(C.modeBo3Btn) || (C.modeBoxes.length > 1 && M_Screens.clicked(C.modeBoxes[1]))) pickMode("bo3");
    else if (M_Screens.clicked(C.modePartyBtn) || (C.modeBoxes.length > 2 && M_Screens.clicked(C.modeBoxes[2]))) pickMode("party");
    else if (M_Screens.keyAccept()) pickMode(["normal", "bo3", "party"][C.modeSel]);
  }

  /** "Normal round" / "Best of 3" etc for screens */
  public function modeLabel():String
  @:privateAccess
  {
    if (C.party) return C.partyN + " PLAYERS";
    return (C.match != null && C.match.bestOf == 1) ? "NORMAL ROUND" : "BEST OF 3";
  }

  /** song id -> mod key, for songs that come from mods (base game songs arent in here) */
  /** {ids:[song ids], keys:[mod keys]} (Reflect is blocked so no object map) */
  public function songModKeys():Dynamic
  @:privateAccess
  {
    var map:Dynamic = {ids: [], keys: []};
    for (f in M_Songs.modFolders())
    {
      var t = "" + f.dir;
      try
      {
        var meta = FileUtil.readJSONFromPath(f.path + "/_polymod_meta.json");
        if (meta != null && meta.title != null) t = "" + meta.title;
      }
      catch (e:Dynamic) {}
      var key = M_Songs.simpleName(t);
      try
      {
        if (!FileUtil.directoryExists(f.path + "/data/songs")) continue;
        for (d in FileUtil.readDir(f.path + "/data/songs"))
        {
          map.ids.push(("" + d).toLowerCase());
          map.keys.push(key);
        }
      }
      catch (e:Dynamic) {}
    }
    return map;
  }

  public function filterFreeplay(fp:Dynamic):Void
  @:privateAccess
  {
    if (C.filteredFreeplay == fp) return;
    C.filteredFreeplay = fp;
    if (C.match == null || C.match.modsOnly != true) return;
    try
    {
      var common:Array<Dynamic> = C.match.common != null ? C.match.common : [];
      var map = songModKeys();
      var songs:Array<Dynamic> = fp.songs;
      if (songs == null) return;
      var keep:Array<Dynamic> = [];
      var removed = 0;
      for (sd in songs)
      {
        if (sd == null)
        {
          keep.push(sd); // random capsule
          continue;
        }
        var id:String = null;
        try
        {
          id = ("" + sd.data.id).toLowerCase();
        }
        catch (e:Dynamic) {}
        var mi = id != null ? map.ids.indexOf(id) : -1;
        var modKey = mi >= 0 ? map.keys[mi] : null;
        if (modKey != null && common.indexOf(modKey) < 0)
        {
          removed++;
          continue;
        }
        keep.push(sd);
      }
      if (removed == 0) return;
      fp.songs = keep;
      fp.generateSongList(fp.currentFilter, true, false);
      trace("FNFOnline: hid " + removed + " songs from mods ur opponent doesnt have");
    }
    catch (e:Dynamic)
    {
      trace("FNFOnline: couldnt filter freeplay: " + e);
    }
  }

  public function getDevice():String
  @:privateAccess
  {
    M_Network.getName();
    var d = C.save.data.device;
    return d == null ? "" : "" + d;
  }

  public function showDevicePrompt(step:Int):Void
  @:privateAccess
  {
    closeDevicePrompt();
    C.deviceOpen = true;
    var dim = new FlxSprite();
    dim.makeGraphic(FlxG.width, FlxG.height, 0xCC000000);
    var box = M_Screens.makeBox(1100, 420, 40);
    box.screenCenter();
    C.devParts = [dim, box];
    if (step == 0)
    {
      var t = M_Screens.bigText(0, box.y + 25, "WHAT ARE U ON");
      t.screenCenter(FlxAxes.X);
      var body = M_Screens.makeText(box.y + 110, "this decides how mods get installed when someone picks one u dont have", 24);
      C.devPc = M_Screens.bigText(0, box.y + 190, "PC");
      C.devIphone = M_Screens.bigText(0, box.y + 190, "IPHONE");
      C.devAndroid = M_Screens.bigText(0, box.y + 190, "ANDROID");
      C.devPc.x = FlxG.width * 0.24 - C.devPc.width / 2;
      C.devIphone.x = FlxG.width * 0.5 - C.devIphone.width / 2;
      C.devAndroid.x = FlxG.width * 0.77 - C.devAndroid.width / 2;
      var notes = M_Screens.makeText(box.y + 290, "PC: installs by itself  |  IPHONE: needs the FNF Shortcut  |  ANDROID: tries (might not work)", 20);
      notes.color = 0xFFAAAAAA;
      C.devParts = C.devParts.concat([t, body, C.devPc, C.devIphone, C.devAndroid, notes]);
      C.devGet = null;
      C.devOk = null;
    }
    else
    {
      var t = M_Screens.bigText(0, box.y + 25, "IPHONE");
      t.screenCenter(FlxAxes.X);
      var body = M_Screens.makeText(box.y + 110, "iPhone doesnt let mods save files, so mods install with an\nApple Shortcut. add it once (one tap) with GET SHORTCUT.\nwhen it runs the first time, save into FNF > mods", 26);
      C.devGet = M_Screens.bigText(0, box.y + 300, "GET SHORTCUT");
      C.devOk = M_Screens.bigText(0, box.y + 300, "OK");
      C.devGet.x = FlxG.width * 0.4 - C.devGet.width / 2;
      C.devOk.x = FlxG.width * 0.78 - C.devOk.width / 2;
      C.devParts = C.devParts.concat([t, body, C.devGet, C.devOk]);
      C.devPc = null;
      C.devIphone = null;
      C.devAndroid = null;
    }
    for (p in C.devParts) C.onlineState.add(p);
  }

  public function closeDevicePrompt():Void
  @:privateAccess
  {
    for (p in C.devParts)
    {
      try
      {
        C.onlineState.remove(p, true);
        p.destroy();
      }
      catch (e:Dynamic) {}
    }
    C.devParts = [];
    C.deviceOpen = false;
  }

  public function setDevice(d:String):Void
  @:privateAccess
  {
    M_Network.getName();
    C.save.data.device = d;
    C.save.flush();
    M_Screens.uiSound("confirmMenu", 1.0);
    if (d == "iphone") showDevicePrompt(1);
    else
    {
      closeDevicePrompt();
      if (C.screenName == "menu") M_Screens2.showNewsIfNew();
    }
  }

  public function updateDevicePrompt():Void
  @:privateAccess
  {
    if (C.devPc != null)
    {
      if (M_Screens.clicked(C.devPc)) setDevice("pc");
      else if (M_Screens.clicked(C.devIphone)) setDevice("iphone");
      else if (M_Screens.clicked(C.devAndroid)) setDevice("android");
    }
    else
    {
      if (M_Screens.clicked(C.devGet))
      {
        M_Screens.uiSound("confirmMenu", 1.0);
        try
        {
          FlxG.openURL(C.SHORTCUT_LINK);
        }
        catch (e:Dynamic) {}
      }
      else if (M_Screens.clicked(C.devOk) || M_Screens.keyAccept() || M_Screens.backPressed())
      {
        closeDevicePrompt();
        if (C.screenName == "menu") M_Screens2.showNewsIfNew();
      }
    }
  }

  public function chatLangIndex():Int
  @:privateAccess
  {
    M_Network.getName();
    var i = C.save.data.chatLang == null ? 0 : C.CHAT_LANGS.indexOf("" + C.save.data.chatLang);
    return i < 0 ? 0 : i;
  }

  public function gchatJoinMsg():Dynamic
  @:privateAccess
  {
    return {t: "gchat_join", lang: C.CHAT_LANGS[chatLangIndex()]};
  }

  /** the digital font only has english letters, this one also has spanish + russian */
  public function unicodeFont():String
  @:privateAccess
  {
    return Paths.font("fnfonline-unicode.ttf");
  }

  public function chatFont(text:String):String
  @:privateAccess
  {
    for (i in 0...text.length) if (text.charCodeAt(i) > 126) return unicodeFont();
    return M_Screens.digitFont();
  }

  /** letters u can type in chat: english, spanish (ñ á ¿ ¡ ...) and russian */
  public function chatCharOk(c:Int):Bool
  @:privateAccess
  {
    return (c >= 33 && c <= 126) || (c >= 161 && c <= 255) || (c >= 1024 && c <= 1279) || c == 8470;
  }

  public function addChatLangButton():Void
  @:privateAccess
  {
    C.chatLangBox = M_Screens.styledBox(210, 38, C.COL_PURPLE, 4);
    C.chatLangBox.x = M_Screens.chatR() - 210 - 6;
    C.chatLangBox.y = M_Screens.gcPanelT() + 4;
    C.onlineState.add(C.chatLangBox);
    C.chatLangText = new FlxText(C.chatLangBox.x, C.chatLangBox.y + 6, 210, C.CHAT_LANG_NAMES[chatLangIndex()], 20);
    C.chatLangText.setFormat(unicodeFont(), 20, 0xFFFFFFFF, "center", FlxTextBorderStyle.OUTLINE, 0xFF000000);
    C.chatLangText.borderSize = 2;
    C.onlineState.add(C.chatLangText);
  }

  public function nextChatLang():Void
  @:privateAccess
  {
    var i = (chatLangIndex() + 1) % C.CHAT_LANGS.length;
    C.save.data.chatLang = C.CHAT_LANGS[i];
    C.save.flush();
    M_Screens.uiSound("scrollMenu", 1.0);
    C.chatLangText.text = C.CHAT_LANG_NAMES[i];
    C.chatMsgs = [];
    C.chatScroll = 0;
    renderChat();
    if (C.chatStatus != null) C.chatStatus.text = "loading messages...";
    if (C.connected) M_Network.send(gchatJoinMsg());
    else M_Network.connect();
  }

  public function buildChat():Void
  @:privateAccess
  {
    C.loginOpen = false;
    C.loginParts = [];
    C.chatMsgs = [];
    C.chatSprites = [];
    C.chatScroll = 0;
    C.chatDraft = "";
    C.chatDraftSticker = null;
    C.chatDraftPreview = null;
    C.chatPickerOpen = false;
    C.chatPickerParts = [];
    C.CHAT_TOP = C.chatGlobal ? M_Screens.gcPanelT() + 46 : 70;
    C.CHAT_BOTTOM = C.chatGlobal ? M_Screens.gcPanelB() - 8 : 470;

    C.chatTitle = M_Screens.makeText(C.chatGlobal ? M_Screens.gcPanelT() + 4 : 22, C.chatGlobal ? "GLOBAL CHAT" : "chat with " + C.chatWith, C.chatGlobal ? 34 : 40);
    C.onlineState.add(C.chatTitle);
    C.chatReportBtn = new FlxText(M_Screens.chatR() - 90, 40, 0, "report", 20);
    C.chatReportBtn.setFormat(M_Screens.digitFont(), 20, 0xFFAAAAAA, "left", FlxTextBorderStyle.OUTLINE, 0xFF000000);
    C.chatReportBtn.borderSize = 2;
    C.onlineState.add(C.chatReportBtn);
    if (C.chatGlobal) C.chatReportBtn.visible = false;
    C.chatLangBox = null;
    C.chatLangText = null;
    if (C.chatGlobal) addChatLangButton();
    var dark = new FlxSprite(M_Screens.chatL(), C.CHAT_TOP - 8);
    dark.makeGraphic(Std.int(M_Screens.chatR() - M_Screens.chatL()), Std.int(C.CHAT_BOTTOM - C.CHAT_TOP + 16), 0x00000000);
    C.onlineState.add(dark);

    C.chatUp = M_Screens.makeArrow("up", C.chatGlobal ? 0.7 : 1.0);
    C.chatUp.x = M_Screens.chatR() - C.chatUp.width;
    C.chatUp.y = C.CHAT_TOP;
    C.onlineState.add(C.chatUp);
    C.chatDown = M_Screens.makeArrow("down", C.chatGlobal ? 0.7 : 1.0);
    C.chatDown.x = M_Screens.chatR() - C.chatDown.width;
    C.chatDown.y = C.CHAT_BOTTOM - C.chatDown.height;
    C.onlineState.add(C.chatDown);

    // typing bar
    var barY = C.chatGlobal ? M_Screens.gcSlotT() : C.CHAT_BOTTOM + 18;
    var barH:Int = C.chatGlobal ? Std.int(M_Screens.gcSlotH()) : 64;
    // typing box: rounded, the boyfriend sticker's blue, black outline
    // the whole bar (typing box, sticker button, SEND) spans the middle of the monitor
    var measure = M_Screens.bigText(0, 0, "SEND");
    var sendLblW:Float = measure.width;
    measure.destroy();
    var typeW:Int = Std.int(M_Screens.chatR() - M_Screens.chatL() - 14 - 70 - 22 - (sendLblW + 44));
    if (C.chatGlobal) typeW = Std.int(M_Screens.gcSlotL1() - M_Screens.gcSlotL0() - 56 - 20); // the grey slot (sticker button sits at its right end)
    if (C.chatGlobal)
    {
      C.chatTypeBox = new FlxSprite();
      C.chatTypeBox.makeGraphic(typeW, barH, 0x00000000); // invisible, the grey slot of the picture is the field
    }
    else (C.chatTypeBox = M_Screens.styledBox(typeW, barH, C.CHAT_BLUE, 6));
    C.chatTypeBox.x = C.chatGlobal ? M_Screens.gcSlotL0() : M_Screens.chatL();
    C.chatTypeBox.y = barY;
    C.onlineState.add(C.chatTypeBox);
    var typeSize:Int = C.chatGlobal ? 28 : 26;
    C.chatTypeText = new FlxText(C.chatTypeBox.x + (C.chatGlobal ? 16 : 24), barY + (C.chatGlobal ? (barH - 34) / 2 : 17), typeW - (C.chatGlobal ? 80 : 110), "", typeSize);
    C.chatTypeText.setFormat(M_Screens.digitFont(), typeSize, C.chatGlobal ? 0xFFFFFFFF : 0xFF10182E, "left");
    C.onlineState.add(C.chatTypeText);
    C.chatStickerBtn = new FlxSprite();
    if (!M_Screens.safeLoad(C.chatStickerBtn, "online/stickerButton")) C.chatStickerBtn.makeGraphic(70, 70, 0xFF3A3D57);
    var stkBtnSize:Int = C.chatGlobal ? 56 : 70;
    C.chatStickerBtn.setGraphicSize(stkBtnSize, stkBtnSize);
    C.chatStickerBtn.updateHitbox();
    C.chatStickerBtn.x = C.chatTypeBox.x + C.chatTypeBox.width + (C.chatGlobal ? 10 : 14);
    C.chatStickerBtn.y = C.chatGlobal ? barY + (barH - stkBtnSize) / 2 : barY - 3;
    C.onlineState.add(C.chatStickerBtn);
    // SEND in a matching box. While it's held it sits a bit lower and darker, like the game's mobile buttons
    (C.chatSendBtn = M_Screens.bigText(0, 0, "SEND"));
    if (C.chatGlobal)
    {
      cast(C.chatSendBtn, FlxText).size = 40;
      C.chatSendBtn.borderSize = 3;
    }
    if (C.chatGlobal)
    {
      C.chatSendBox = new FlxSprite();
      C.chatSendBox.makeGraphic(Std.int(M_Screens.gcSlotR1() - M_Screens.gcSlotR0()), barH, 0x00000000); // invisible, the light slot of the picture is the button
    }
    else (C.chatSendBox = M_Screens.styledBox(Std.int(C.chatSendBtn.width + 44), 72, C.CHAT_BLUE, 6));
    C.chatSendBox.x = C.chatGlobal ? M_Screens.gcSlotR0() : C.chatStickerBtn.x + C.chatStickerBtn.width + 22;
    C.chatSendBox.y = C.chatGlobal ? barY : barY - 4;
    C.chatSendBtn.x = C.chatSendBox.x + (C.chatSendBox.width - C.chatSendBtn.width) / 2;
    C.chatSendBtn.y = C.chatSendBox.y + (C.chatSendBox.height - C.chatSendBtn.height) / 2;
    C.chatSendBaseY = C.chatSendBox.y;
    C.chatSendLblY = C.chatSendBtn.y;
    C.onlineState.add(C.chatSendBox);
    C.onlineState.add(C.chatSendBtn);
    C.chatStatus = M_Screens.makeText(C.chatGlobal ? (C.CHAT_TOP + C.CHAT_BOTTOM) / 2 - 16 : barY + 74, "loading messages...", C.chatGlobal ? 28 : 20);
    C.chatStatus.color = 0xFFAAAAAA;
    C.onlineState.add(C.chatStatus);
    refreshDraft();
    M_Screens.addBackButton();
    if (C.chatGlobal && C.backBtn != null)
    {
      // small, in the title row of the chatbox
      C.backBtn.scale.set(0.5, 0.5);
      C.backBtn.updateHitbox();
      C.backBtn.x = M_Screens.chatL();
      C.backBtn.y = M_Screens.gcPanelT() + 4;
    }

    if (C.connected) M_Network.send(C.chatGlobal ? gchatJoinMsg() : {t: "chat_history", with: C.chatWith});
    else M_Network.connect();
  }

  public function refreshDraft():Void
  @:privateAccess
  {
    if (C.chatTypeText == null) return;
    var typeFont = chatFont(C.chatDraft);
    if (cast(C.chatTypeText, FlxText).font != typeFont) cast(C.chatTypeText, FlxText).font = typeFont;
    C.chatTypeText.text = C.chatDraft == "" ? (C.chatGlobal ? "TYPE" : "tap here to type...") : C.chatDraft;
    if (C.chatGlobal) C.chatTypeText.color = C.chatDraft == "" ? 0xFFB5B5B5 : 0xFFFFFFFF; // light on the dark grey slot
    else C.chatTypeText.color = C.chatDraft == "" ? 0xFF3C5A7A : 0xFF10182E; // dark on the blue box
    if (C.chatDraftPreview != null)
    {
      C.onlineState.remove(C.chatDraftPreview, true);
      C.chatDraftPreview.destroy();
      C.chatDraftPreview = null;
    }
    if (C.chatDraftSticker != null)
    {
      var p = makeStickerSprite(C.chatDraftSticker, 56);
      if (p != null)
      {
        M_Stickers.placeCentered(p, C.chatTypeBox.x + C.chatTypeBox.width - 36, C.chatTypeBox.y + C.chatTypeBox.height / 2);
        C.onlineState.add(p);
        C.chatDraftPreview = p;
      }
    }
  }

  /** a sticker that fits in a size x size square (or null if it doesnt exist here) */
  public function makeStickerSprite(path:String, size:Float):Dynamic
  @:privateAccess
  {
    try
    {
      var spr = new FunkinSprite();
      spr.loadTexture(path);
      if (spr.graphic == null)
      {
        spr.destroy();
        return null;
      }
      M_Stickers.centerScaled(spr, size / Math.max(spr.frameWidth, spr.frameHeight));
      spr.antialiasing = true;
      return spr;
    }
    catch (e:Dynamic) {}
    return null;
  }

  public function chatGotHistory(msg:Dynamic):Void
  @:privateAccess
  {
    if (C.screenName != "chat" || C.chatWith == null) return;
    if (msg.t == "gchat_history" ? !C.chatGlobal : (C.chatGlobal || ("" + msg.with).toLowerCase() != C.chatWith.toLowerCase())) return;
    if (C.chatGlobal)
    {
      var want = C.CHAT_LANGS[chatLangIndex()];
      // an old server has just one chat and sends no language
      if (msg.lang == null && want != "en")
      {
        if (C.chatStatus != null) C.chatStatus.text = "the server needs updating for this chat";
        return;
      }
      if (msg.lang != null && msg.lang != want) return; // late reply from the chat i just left
    }
    C.chatMsgs = msg.msgs != null ? msg.msgs : [];
    C.chatScroll = 0;
    renderChat();
    if (C.chatStatus != null) C.chatStatus.text = C.chatMsgs.length == 0 ? "no messages yet, say hi!" : "";
  }

  public function globalGotMessage(m:Dynamic):Void
  @:privateAccess
  {
    if (C.screenName != "chat" || !C.chatGlobal) return;
    C.chatMsgs.push(m);
    while (C.chatMsgs.length > 60) C.chatMsgs.shift();
    if (C.chatScroll < 40) (C.chatScroll = 0);
    renderChat();
    if (C.chatStatus != null) C.chatStatus.text = "";
  }

  public function chatGotMessage(m:Dynamic):Void
  @:privateAccess
  {
    var from = "" + m.from;
    var me = C.myServerName != null ? C.myServerName : M_Network.getName();
    var other = from.toLowerCase() == me.toLowerCase() ? "" + m.to : from;
    if (C.screenName == "chat" && !C.chatGlobal && C.chatWith != null && other.toLowerCase() == C.chatWith.toLowerCase())
    {
      C.chatMsgs.push(m);
      while (C.chatMsgs.length > 50) C.chatMsgs.shift();
      C.chatScroll = 0;
      renderChat();
      if (C.chatStatus != null) C.chatStatus.text = "";
      if (from.toLowerCase() != me.toLowerCase())
      {
        M_Screens.uiSound("scrollMenu", 1.0);
        M_Network.send({t: "chat_read", with: other});
      }
      return;
    }
    if (from.toLowerCase() == me.toLowerCase()) return;
    // somewhere else: little banner + the friends list shows it unread
    var preview = m.text != null && m.text != "" ? "" + m.text : "sent a sticker";
    if (preview.length > 60) preview = preview.substr(0, 60) + "...";
    if (C.onlineState != null && FlxG.state == C.onlineState) putToast(from + ": " + preview);
    if (C.screenName == "friends" && C.connected) M_Network.send({t: "friends_list"});
  }

  public function putToast(text:String):Void
  @:privateAccess
  {
    try
    {
      var t = new FlxText(0, 0, FlxG.width * 0.6, text, 24);
      t.setFormat(M_Screens.digitFont(), 24, 0xFFFFFFFF, "center", FlxTextBorderStyle.OUTLINE, 0xFF000000);
      t.borderSize = 2;
      var bg = new FlxSprite();
      bg.makeGraphic(Std.int(FlxG.width * 0.6 + 30), Std.int(t.height + 20), 0xDD3A2B6B);
      bg.screenCenter(FlxAxes.X);
      bg.y = FlxG.height - bg.height - 90;
      t.x = bg.x + 15;
      t.y = bg.y + 10;
      C.onlineState.add(bg);
      C.onlineState.add(t);
      M_Screens.uiSound("scrollMenu", 1.0);
      var host = C.onlineState;
      M_Network.later(4, function(tm:Dynamic) {
        M_Spectate.fadeAway(host, bg);
        M_Spectate.fadeAway(host, t);
      });
    }
    catch (e:Dynamic) {}
  }

  /** a tappable part of a message (name, picture, bubble, sticker): tapping it opens the message menu */
  public function msgHit(spr:Dynamic, m:Dynamic, mine:Bool):Dynamic
  @:privateAccess
  {
    return {t: spr, name: "" + m.from, text: m.text, sticker: m.sticker, mine: mine};
  }

  /** while a popup (sticker picker / message menu) is open the chat underneath is hidden, so nothing draws on top of it */
  public function chatChromeVis(v:Bool):Void
  @:privateAccess
  {
    var all:Array<Dynamic> = [C.chatTitle, C.chatUp, C.chatDown, C.chatTypeBox, C.chatTypeText, C.chatStickerBtn, C.chatSendBox, C.chatSendBtn, C.chatDraftPreview, C.chatStatus, C.chatLangBox, C.chatLangText];
    for (c in all)
    {
      try
      {
        if (c != null) c.visible = v;
      }
      catch (e:Dynamic) {}
    }
  }

  /** draws the messages bottom-up: mine on the right, theirs on the left.
   *  a sticker alone is big, a sticker with text is small next to it */
  public function renderChat():Void
  @:privateAccess
  {
    for (s in C.chatSprites)
    {
      try
      {
        C.onlineState.remove(s, true);
        s.destroy();
      }
      catch (e:Dynamic) {}
    }
    C.chatSprites = [];
    C.chatNameHits = [];
    var me = (C.myServerName != null ? C.myServerName : M_Network.getName()).toLowerCase();
    var maxW = C.chatGlobal ? (M_Screens.chatR() - M_Screens.chatL()) * 0.6 : Math.min(FlxG.width * 0.55, M_Screens.chatR() - M_Screens.chatL() - 300);
    var msgSize:Int = C.chatGlobal ? 26 : 22;
    var y = C.CHAT_BOTTOM + C.chatScroll;
    var total:Float = 0;
    var i = C.chatMsgs.length - 1;
    while (i >= 0)
    {
      var m = C.chatMsgs[i];
      i--;
      var mine = ("" + m.from).toLowerCase() == me;
      var hasText = m.text != null && m.text != "";
      var hasSticker = m.sticker != null && m.sticker != "";
      var parts:Array<Dynamic> = [];
      var h:Float = 0;
      var txt:Dynamic = null;
      if (hasText)
      {
        txt = new FlxText(0, 0, 0, "" + m.text, msgSize);
        txt.setFormat(chatFont("" + m.text), msgSize, mine ? 0xFF000000 : 0xFFFFFFFF, "left");
        if (txt.width > maxW)
        {
          txt.fieldWidth = maxW;
          cast(txt, FlxText).wordWrap = true;
        }
      }
      var stickerSize:Float = hasText ? (C.chatGlobal ? 36 : 44) : (C.chatGlobal ? 90 : 110); // sticker alone = BIG
      var stk = hasSticker ? makeStickerSprite("" + m.sticker, stickerSize) : null;
      var bubbleW:Float = 0;
      var bubbleH:Float = 0;
      if (txt != null)
      {
        bubbleW = txt.width + 20 + (stk != null ? stickerSize + 10 : 0);
        bubbleH = Math.max(txt.height + 8, stk != null ? stickerSize + 8 : 0);
      }
      else if (stk != null)
      {
        bubbleW = stickerSize + 10;
        bubbleH = stickerSize + 10;
      }
      else continue;
      var nameH:Float = C.chatGlobal ? 24 : 18;
      h = bubbleH + nameH + 4;
      y -= h;
      total += h;
      var withPic = C.chatGlobal && !mine;
      var bx = mine ? M_Screens.chatR() - (C.chatGlobal ? 64 : 170) - bubbleW : (withPic ? M_Screens.chatL() + 50 : M_Screens.chatL() + 20);
      var by = y + nameH;
      if (withPic)
      {
        // their profile picture next to the message
        var pic = new FlxSprite(M_Screens.chatL() + 10, by);
        try
        {
          M_Profile.loadPfpInto(pic, M_Screens.pfpOfProfile(m));
        }
        catch (e:Dynamic) {}
        pic.antialiasing = true;
        pic.setGraphicSize(30, 30);
        pic.updateHitbox();
        parts.push(pic);
        C.chatNameHits.push(msgHit(pic, m, mine));
      }
      var who = mine ? "you" : "" + m.from;
      if (C.chatGlobal && !mine) who += (m.owner == true ? " [OWNER]" : "") + badgeTag(m);
      var label = new FlxText(bx, y + 1, 0, who, C.chatGlobal ? 20 : 16);
      label.setFormat(M_Screens.digitFont(), C.chatGlobal ? 20 : 16, (C.chatGlobal && !mine) ? 0xFFFFD84A : 0xFFAAAAAA, "left", FlxTextBorderStyle.OUTLINE, 0xFF000000);
      label.borderSize = 2;
      if (C.chatGlobal) C.chatNameHits.push(msgHit(label, m, mine));
      if (mine) label.x = bx + bubbleW - label.width;
      parts.push(label);
      if (txt != null)
      {
        var bubble = new FlxSprite(bx, by);
        bubble.makeGraphic(Std.int(bubbleW), Std.int(bubbleH), mine ? 0xFFFFFFFF : 0xFF4A3B8C);
        parts.push(bubble);
        if (C.chatGlobal) C.chatNameHits.push(msgHit(bubble, m, mine));
        txt.x = bx + 10;
        txt.y = by + (bubbleH - txt.height) / 2;
        parts.push(txt);
        if (stk != null)
        {
          M_Stickers.placeCentered(stk, bx + bubbleW - 10 - stickerSize / 2, by + bubbleH / 2);
          parts.push(stk);
          if (C.chatGlobal) C.chatNameHits.push(msgHit(stk, m, mine));
        }
      }
      else
      {
        M_Stickers.placeCentered(stk, bx + bubbleW / 2, by + bubbleH / 2);
        parts.push(stk);
        if (C.chatGlobal) C.chatNameHits.push(msgHit(stk, m, mine));
      }
      // only whats inside the chat area shows
      var inside = y >= C.CHAT_TOP - 2 && y + h <= C.CHAT_BOTTOM + 2;
      for (p in parts)
      {
        p.visible = inside && !C.chatPickerOpen && !C.cardOpen;
        C.onlineState.add(p);
        C.chatSprites.push(p);
      }
      if (y < C.CHAT_TOP - 600) break; // way above, stop making sprites
    }
    C.chatMaxScroll = Math.max(0, total - (C.CHAT_BOTTOM - C.CHAT_TOP));
    if (C.chatUp != null)
    {
      C.chatUp.alpha = C.chatScroll < C.chatMaxScroll ? 1 : 0.3;
      C.chatDown.alpha = C.chatScroll > 0 ? 1 : 0.3;
    }
  }

  public function sendChat():Void
  @:privateAccess
  {
    var text = M_Screens2.trimStr(C.chatDraft);
    if (text == "" && C.chatDraftSticker == null) return;
    if (!C.connected)
    {
      if (C.chatStatus != null) C.chatStatus.text = "not connected, reconnecting...";
      M_Network.connect();
      return;
    }
    if (C.chatGlobal) M_Network.send({t: "gchat_send", lang: C.CHAT_LANGS[chatLangIndex()], text: text, sticker: C.chatDraftSticker});
    else M_Network.send({t: "chat_send", to: C.chatWith, text: text, sticker: C.chatDraftSticker});
    M_Screens.uiSound("confirmMenu", 1.0);
    C.chatDraft = "";
    C.chatDraftSticker = null;
    refreshDraft();
  }

  // ---------- sticker picker for chat (pages of stickers)

  public function openChatPicker():Void
  @:privateAccess
  {
    closeChatPicker();
    C.chatPickerOpen = true;
    chatChromeVis(false);
    renderChat();
    var dim = new FlxSprite();
    dim.makeGraphic(FlxG.width, FlxG.height, 0xBB000000);
    var box = M_Screens.makeBox(FlxG.width - 160, 470, 30);
    box.screenCenter();
    var title = M_Screens.makeText(box.y + 16, "pick a sticker", 30);
    C.chatPickerPrev = M_Screens.bigText(0, box.y + box.height - 90, "BACK");
    C.chatPickerNext = M_Screens.bigText(0, box.y + box.height - 90, "NEXT");
    C.chatPickerClose = M_Screens.bigText(0, box.y + box.height - 90, "CLOSE");
    C.chatPickerPrev.x = box.x + 40;
    C.chatPickerNext.x = box.x + box.width - C.chatPickerNext.width - 40;
    C.chatPickerClose.screenCenter(FlxAxes.X);
    C.chatPickerParts = [dim, box, title, C.chatPickerPrev, C.chatPickerNext, C.chatPickerClose];
    for (p in C.chatPickerParts) C.onlineState.add(p);
    renderChatPickerPage(box);
  }

  public function renderChatPickerPage(box:Dynamic):Void
  @:privateAccess
  {
    if (box != null) (C.chatPickerBox = box);
    box = C.chatPickerBox;
    for (it in C.chatPickerItems)
    {
      try
      {
        C.onlineState.remove(it.spr, true);
        it.spr.destroy();
      }
      catch (e:Dynamic) {}
    }
    C.chatPickerItems = [];
    var paths = M_Stickers.allStickers();
    var per = C.CHAT_PICK_COLS * C.CHAT_PICK_ROWS;
    var pages = Std.int((paths.length + per - 1) / per);
    if (C.chatPickerPage >= pages) (C.chatPickerPage = pages - 1);
    if (C.chatPickerPage < 0) (C.chatPickerPage = 0);
    var cell:Float = 100;
    var startX = box.x + (box.width - C.CHAT_PICK_COLS * cell) / 2;
    var startY = box.y + 60;
    for (n in 0...per)
    {
      var idx = C.chatPickerPage * per + n;
      if (idx >= paths.length) break;
      var spr = makeStickerSprite(paths[idx], cell - 14);
      if (spr == null) continue;
      var cx = startX + (n % C.CHAT_PICK_COLS) * cell + cell / 2;
      var cy = startY + Std.int(n / C.CHAT_PICK_COLS) * cell + cell / 2;
      M_Stickers.placeCentered(spr, cx, cy);
      C.onlineState.add(spr);
      C.chatPickerItems.push({spr: spr, path: paths[idx], cx: cx, cy: cy});
    }
    C.chatPickerPrev.alpha = C.chatPickerPage > 0 ? 1 : 0.3;
    C.chatPickerNext.alpha = C.chatPickerPage < pages - 1 ? 1 : 0.3;
  }

  public function closeChatPicker():Void
  @:privateAccess
  {
    for (it in C.chatPickerItems)
    {
      try
      {
        C.onlineState.remove(it.spr, true);
        it.spr.destroy();
      }
      catch (e:Dynamic) {}
    }
    C.chatPickerItems = [];
    for (p in C.chatPickerParts)
    {
      try
      {
        C.onlineState.remove(p, true);
        p.destroy();
      }
      catch (e:Dynamic) {}
    }
    C.chatPickerParts = [];
    C.chatPickerOpen = false;
    if (C.screenName == "chat" && C.chatTypeBox != null)
    {
      chatChromeVis(true);
      renderChat();
    }
  }

  public function tapAt(cx:Float, cy:Float, half:Float):Bool
  @:privateAccess
  {
    try
    {
      if (!TouchUtil.justReleased || TouchUtil.touch == null) return false;
      var p = M_Screens.monitorOn() ? M_Screens.pointerWorld() : TouchUtil.touch.getScreenPosition(null);
      return Math.abs(p.x - cx) <= half && Math.abs(p.y - cy) <= half;
    }
    catch (e:Dynamic) {}
    return false;
  }

  public function updateChatPicker():Void
  @:privateAccess
  {
    if (M_Screens.backPressed() || M_Screens.clicked(C.chatPickerClose))
    {
      closeChatPicker();
      return;
    }
    if (M_Screens.clicked(C.chatPickerPrev))
    {
      C.chatPickerPage = C.chatPickerPage - 1;
      renderChatPickerPage(null);
      return;
    }
    if (M_Screens.clicked(C.chatPickerNext))
    {
      C.chatPickerPage = C.chatPickerPage + 1;
      renderChatPickerPage(null);
      return;
    }
    for (it in C.chatPickerItems)
    {
      if (tapAt(it.cx, it.cy, 48))
      {
        C.chatDraftSticker = it.path;
        M_Screens.uiSound("confirmMenu", 1.0);
        closeChatPicker();
        refreshDraft();
        return;
      }
    }
  }

  /** SEND looks pushed in while a finger is on it (lower + darker), back up when let go */
  public function updateSendLook():Void
  @:privateAccess
  {
    if (C.chatSendBox == null || C.chatSendBtn == null) return;
    var held:Bool = !C.loginOpen && TouchUtil.pressed && (M_Screens.tapOver(C.chatSendBox) || M_Screens.tapOver(C.chatSendBtn));
    var push:Float = held ? 5 : 0;
    C.chatSendBox.y = C.chatSendBaseY + push;
    C.chatSendBtn.y = C.chatSendLblY + push;
    C.chatSendBox.color = held ? 0xFFA8A8A8 : 0xFFFFFFFF;
    C.chatSendBtn.color = held ? 0xFFC8C8C8 : 0xFFFFFFFF;
  }

  public function updateChat(elapsed:Float):Void
  @:privateAccess
  {
    M_Screens.tickArrow(C.chatUp);
    M_Screens.tickArrow(C.chatDown);
    updateSendLook();
    if (C.loginOpen)
    {
      M_Screens3.updateLogin(elapsed);
      return;
    }
    if (M_Profile.updateCard()) return;
    if (C.chatGlobal)
    {
      for (h in C.chatNameHits)
      {
        try
        {
          if (h.t.visible && h.t.y > C.CHAT_TOP - 10 && h.t.y < C.CHAT_BOTTOM && M_Screens.clicked(h.t))
          {
            M_Screens.uiSound("scrollMenu", 1.0);
            C.cardMsg = h;
            M_Profile.openCard(h.name);
            return;
          }
        }
        catch (e:Dynamic) {}
      }
    }
    if (C.chatPickerOpen)
    {
      updateChatPicker();
      return;
    }
    if (C.chatGlobal && C.chatLangBox != null && M_Screens.clicked(C.chatLangBox))
    {
      nextChatLang();
      return;
    }
    if (M_Screens.backPressed())
    {
      M_Screens.uiSound("cancelMenu", 1.0);
      if (C.chatGlobal)
      {
        C.chatGlobal = false;
        if (C.connected) M_Network.send({t: "gchat_leave"});
        M_Network.goScreen("menu");
      }
      else M_Network.goScreen("friends");
      return;
    }
    var scrolled = false;
    if (M_Screens.clicked(C.chatUp) || FlxG.keys.anyJustPressed([38, 33]))
    {
      C.chatScroll = Math.min(C.chatMaxScroll, C.chatScroll + 160);
      scrolled = true;
    }
    if (M_Screens.clicked(C.chatDown) || FlxG.keys.anyJustPressed([40, 34]))
    {
      C.chatScroll = Math.max(0, C.chatScroll - 160);
      scrolled = true;
    }
    if (FlxG.mouse.wheel != 0)
    {
      C.chatScroll = Math.max(0, Math.min(C.chatMaxScroll, C.chatScroll + FlxG.mouse.wheel * 60));
      scrolled = true;
    }
    if (scrolled)
    {
      renderChat();
      return;
    }
    if (M_Screens.clicked(C.chatTypeBox) || M_Screens.clicked(C.chatTypeText) || FlxG.keys.anyJustPressed([84])) // T
    {
      M_Screens2.openPopup("chat", false);
      return;
    }
    if (C.chatReportBtn != null && M_Screens.clicked(C.chatReportBtn))
    {
      C.reportTarget = C.chatWith;
      M_Screens2.openPopup("report", false);
      return;
    }
    if (M_Screens.clicked(C.chatStickerBtn))
    {
      M_Screens.uiSound("scrollMenu", 1.0);
      openChatPicker();
      return;
    }
    if (C.chatDraftPreview != null && M_Screens.clicked(C.chatDraftPreview))
    {
      C.chatDraftSticker = null; // tap the little preview to remove it
      refreshDraft();
      return;
    }
    if (M_Screens.clicked(C.chatSendBtn) || M_Screens.clicked(C.chatSendBox) || FlxG.keys.anyJustPressed([13])) sendChat();
  }
}
