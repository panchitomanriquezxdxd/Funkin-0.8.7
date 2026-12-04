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

// KICKED, OPPONENT ARROWS, ADMIN PANEL, IN THE SONG
//
// gotKicked() = what shows when u get kicked / banned
// remoteHit() = shows ur opponents hits on their arrows
// buildOwner() = the admin panel
// fixBrokenMasks() / fixMissingProps() = fixes for stages that break on some versions
// setupPlay() = sets up the song when it starts (sides, health bar, characters)
// openLeaveAsk() = the "leave the match?" popup
//
// sections in here: kicked, arrows, owner, gameplay

class FNFOnlineOwner
{
  public function new() {}

  // links to the main file (C = all the shared variables) and the other parts
  public var C:FNFOnline = null;
  public var M_Chat:FNFOnlineChat = null;
  public var M_Colors:FNFOnlineColors = null;
  public var M_Network:FNFOnlineNetwork = null;
  public var M_Profile:FNFOnlineProfile = null;
  public var M_Screens:FNFOnlineScreens = null;
  public var M_Screens2:FNFOnlineScreens2 = null;
  public var M_Screens3:FNFOnlineScreens3 = null;
  public var M_Stickers:FNFOnlineStickers = null;

  /** the main file calls this when the mod loads */
  public function linkUp():Void
  @:privateAccess
  {
    C = FNFOnline.instance;
    M_Chat = C.M_Chat;
    M_Colors = C.M_Colors;
    M_Network = C.M_Network;
    M_Profile = C.M_Profile;
    M_Screens = C.M_Screens;
    M_Screens2 = C.M_Screens2;
    M_Screens3 = C.M_Screens3;
    M_Stickers = C.M_Stickers;
  }


  // ------------------------------------------------------------------ kicked / banned

  public function gotKicked(msg:String):Void
  @:privateAccess
  {
    M_Network.disconnect();
    C.matchActive = false;
    C.inMatch = false;
    C.matched = false;
    C.pick = null;
    C.goingToResults = false;
    C.noticeMsg = msg;
    M_Screens.uiSound("cancelMenu", 1.0);
    M_Network.goScreen("menu");
  }

  /** true = opponent notes wait for the real players hits instead of the bot */
  public function realArrows():Bool
  @:privateAccess
  {
    return !C.party && C.inMatch && C.allowedToStart && C.connected && !C.opponentLeft && !C.serverDown && !C.opponentFinished;
  }

  public function opponentChar(play:Dynamic):Dynamic
  @:privateAccess
  {
    if (play.currentStage == null) return null;
    return C.swapped ? play.currentStage.getBoyfriend() : play.currentStage.getDad();
  }

  public function remoteHit(play:Dynamic, note:Dynamic):Void
  @:privateAccess
  {
    var line = play.opponentStrumline;
    var opp = opponentChar(play);
    if (opp != null)
    {
      opp.playSingAnimation(note.direction, false);
      opp.holdTimer = 0;
    }
    if (note.holdNoteSprite != null) note.holdNoteSprite.visible = true;
    line.hitNote(note);
    if (note.holdNoteSprite != null) line.playNoteHoldCover(note.holdNoteSprite);
    C.oppMuted = false;
  }

  public function remoteMiss(play:Dynamic, note:Dynamic):Void
  @:privateAccess
  {
    note.hasMissed = true;
    play.opponentStrumline.killNote(note);
    var opp = opponentChar(play);
    if (opp != null) opp.playSingAnimation(note.direction, true);
    C.oppMuted = true;
  }

  public function updateRemoteArrows(play:Dynamic):Void
  @:privateAccess
  {
    // scripts run slow on phones: dont walk every note every frame, ~40 times a second is plenty
    (C.arrowScanTimer = C.arrowScanTimer + (FlxG.elapsed));
    if (C.remoteNotes.length == 0 && C.arrowScanTimer < 0.025) return;
    C.arrowScanTimer = 0;
    if (play.opponentStrumline == null || play.opponentStrumline.notes == null) return;
    var songPos:Float = Conductor.instance.songPosition;
    var members:Array<Dynamic> = play.opponentStrumline.notes.members;

    // apply what the other player did
    if (C.remoteNotes.length > 0)
    {
      var list = C.remoteNotes;
      C.remoteNotes = [];
      for (ev in list)
      {
        for (note in members)
        {
          if (note == null || !note.alive || note.hasBeenHit) continue;
          if (note.direction != ev.d || Math.abs(note.strumTime - ev.t) > 3) continue;
          if (ev.m == 1) remoteMiss(play, note);
          else remoteHit(play, note);
          break;
        }
      }
    }

    var live = realArrows();
    for (note in members)
    {
      if (note == null || note.strumTime > songPos || !note.alive || note.hasBeenHit) continue;
      if (!live)
      {
        // opponent gone: the games own bot plays from here, we only finish notes it already skipped
        if (note.hasMissed) remoteHit(play, note);
        continue;
      }
      if (songPos - note.strumTime > 1500)
      {
        // no info for this note (lag): let the bot play it
        remoteHit(play, note);
        continue;
      }
      // waiting for the real players result: hide it at the arrows instead of scrolling past
      note.visible = false;
      if (note.holdNoteSprite != null)
      {
        note.holdNoteSprite.visible = false;
        note.holdNoteSprite.handledMiss = true; // stops the game playing a miss anim while we wait
      }
    }

    // their voice cuts out when they miss, like urs does
    if (play.vocals != null)
    {
      if (C.swapped) play.vocals.playerVolume = C.oppMuted ? 0 : 1;
      else play.vocals.opponentVolume = C.oppMuted ? 0 : 1;
    }
  }

  public function makeSmallBtn(x:Float, y:Float, label:String):Dynamic
  @:privateAccess
  {
    var t = new FlxText(x, y, 0, label, 22);
    t.setFormat(M_Screens.digitFont(), 22, 0xFFFFD84A, "left", FlxTextBorderStyle.OUTLINE, 0xFF000000);
    t.borderSize = 2;
    C.onlineState.add(t);
    return t;
  }

  public function buildOwner():Void
  @:privateAccess
  {
    C.loginOpen = false;
    C.loginParts = [];
    C.ownerAll = [];
    C.ownerEntries = [];
    C.ownerRows = [];
    C.ownerSel = 0;
    C.ownerScroll = 0;
    C.ownerTimer = 0;
    C.ownerConfirm = "";
    var title = M_Screens.bigText(0, 20, "OWNER TOOLS");
    title.screenCenter(FlxAxes.X);
    title.color = 0xFFFFD84A;
    C.onlineState.add(title);

    // top left: what just happened (who came online, kicks...)
    (C.ownerLogText = new FlxText(15, 8, 380, "", 16));
    C.ownerLogText.setFormat(M_Screens.digitFont(), 16, 0xFFFFFFFF, "left", FlxTextBorderStyle.OUTLINE, 0xFF000000);
    C.ownerLogText.borderSize = 1;
    C.onlineState.add(C.ownerLogText);
    refreshOwnerLog();

    var listH = Std.int(FlxG.height * 0.62);
    var dark = new FlxSprite(40, 105);
    dark.makeGraphic(FlxG.width - 80, listH, 0x00000000);
    C.onlineState.add(dark);

    // list lines (reused while scrolling)
    for (i in 0...C.OWNER_ROWS)
    {
      var t = new FlxText(60, 115 + i * 36, FlxG.width - 260, "", 24);
      t.setFormat(M_Screens.digitFont(), 24, 0xFFFFFFFF, "left");
      C.onlineState.add(t);
      C.ownerRows.push(t);
    }

    // scroll buttons on the right of the list (for phones)
    (C.upBtn = M_Screens.bigText(0, 120, "UP"));
    C.upBtn.x = FlxG.width - C.upBtn.width - 60;
    C.downBtn = M_Screens.bigText(0, 105 + listH - 90, "DOWN");
    C.downBtn.x = FlxG.width - C.downBtn.width - 60;
    C.onlineState.add(C.upBtn);
    C.onlineState.add(C.downBtn);

    // small buttons under the list
    var rowY = 105 + listH + 8;
    C.filterBtn = makeSmallBtn(50, rowY, "");
    C.searchBtn = makeSmallBtn(290, rowY, "");
    C.copyNameBtn = makeSmallBtn(520, rowY, "COPY NAME [C]");
    C.kickAllBtn = makeSmallBtn(720, rowY, "KICK ALL");
    C.announceBtn = makeSmallBtn(870, rowY, "ANNOUNCE [N]");
    C.infoBtn = makeSmallBtn(1060, rowY, "INFO [I]");
    C.serverBtn = makeSmallBtn(15, 76, "SERVER [TAB]");
    C.serverBtn.color = 0xFF7CFF7C;
    if (FlxG.onMobile) C.infoBtn.text = ""; // phones: tap a player twice instead
    (C.infoOpen = false);
    C.infoParts = [];
    C.kickAllBtn.color = 0xFFFF7777;
    refreshOwnerButtons();

    C.kickBtn = M_Screens.bigText(0, FlxG.height * 0.83, "KICK");
    C.banBtn = M_Screens.bigText(0, FlxG.height * 0.83, "BAN");
    C.unbanBtn = M_Screens.bigText(0, FlxG.height * 0.83, "UNBAN");
    C.kickBtn.x = FlxG.width * 0.2 - C.kickBtn.width / 2;
    C.banBtn.x = FlxG.width * 0.5 - C.banBtn.width / 2;
    C.unbanBtn.x = FlxG.width * 0.8 - C.unbanBtn.width / 2;
    C.onlineState.add(C.kickBtn);
    C.onlineState.add(C.banBtn);
    C.onlineState.add(C.unbanBtn);

    C.ownerStatsText = M_Screens.makeText(FlxG.height - 70, "", 18);
    C.ownerStatsText.color = 0xFFAAAAAA;
    C.onlineState.add(C.ownerStatsText);
    C.ownerStatusText = M_Screens.makeText(FlxG.height - 42, "loading players...", 22);
    C.onlineState.add(C.ownerStatusText);
    M_Screens.addBackButton();

    if (C.connected) M_Network.send({t: "admin_list"});
    else M_Network.connect();
  }

  public function refreshOwnerButtons():Void
  @:privateAccess
  {
    if (C.filterBtn == null) return;
    C.filterBtn.text = "SHOW: " + C.OWNER_FILTERS[C.ownerFilter] + " [F]";
    C.searchBtn.text = C.ownerSearch == "" ? "SEARCH [/]" : "SEARCH: " + C.ownerSearch + " [/]";
  }

  public function ownerStatus(msg:String):Void
  @:privateAccess
  {
    if (C.ownerStatusText != null && C.screenName == "owner") C.ownerStatusText.text = msg;
  }

  public function ownerAddLog(msg:String):Void
  @:privateAccess
  {
    C.ownerLog.push({msg: msg, at: C.ownerClock});
    while (C.ownerLog.length > 3) C.ownerLog.shift();
    refreshOwnerLog();
  }

  public function refreshOwnerLog():Void
  @:privateAccess
  {
    if (C.ownerLogText == null || C.screenName != "owner") return;
    var lines = "";
    var i = C.ownerLog.length - 1;
    while (i >= 0)
    {
      var en = C.ownerLog[i];
      var ago = Std.int(C.ownerClock - en.at);
      var when = ago < 60 ? ago + "s" : Std.int(ago / 60) + "m";
      lines += en.msg + " (" + when + " ago)\n";
      i--;
    }
    C.ownerLogText.text = lines;
  }

  /** everyone: online first, then offline, then banned */
  public function ownerGotList(msg:Dynamic):Void
  @:privateAccess
  {
    if (C.screenName != "owner" || C.onlineState == null) return;
    var keepName = (C.ownerSel < C.ownerEntries.length) ? C.ownerEntries[C.ownerSel].name : null;
    C.ownerPlayers = msg.players;
    if (C.ownerPlayers == null) (C.ownerPlayers = []);
    var accounts:Array<Dynamic> = msg.accounts;
    var bannedLower:Array<Dynamic> = msg.banned;
    if (accounts == null) accounts = [];
    if (bannedLower == null) bannedLower = [];

    var isBanned = function(n:String):Bool {
      var low = n.toLowerCase();
      for (b in bannedLower) if (("" + b).toLowerCase() == low) return true;
      return false;
    };
    var onlineNames:Array<String> = [];
    for (pl in C.ownerPlayers) onlineNames.push(("" + pl.name).toLowerCase());
    var accountNames:Array<String> = [];
    for (a in accounts) accountNames.push(("" + a).toLowerCase());

    // what changed since the last refresh
    if (C.ownerPrevOnline != null)
    {
      for (pl in C.ownerPlayers)
        if (C.ownerPrevOnline.indexOf(("" + pl.name).toLowerCase()) < 0) ownerAddLog(pl.name + " came online");
      for (old in C.ownerPrevOnline)
        if (onlineNames.indexOf(old) < 0) ownerAddLog(old + " went offline");
    }
    if (C.ownerPrevAccounts != null)
    {
      for (a in accounts)
        if (C.ownerPrevAccounts.indexOf(("" + a).toLowerCase()) < 0) ownerAddLog("new account: " + a);
    }
    C.ownerPrevOnline = onlineNames;
    C.ownerPrevAccounts = accountNames;

    var online:Array<Dynamic> = [];
    var offline:Array<Dynamic> = [];
    var banned:Array<Dynamic> = [];
    var inMatchN = 0;
    var searchingN = 0;
    var roomN = 0;
    for (pl in C.ownerPlayers)
    {
      online.push({name: pl.name, state: "online", status: pl.status});
      if (pl.status == "in a match") inMatchN++;
      else if (pl.status == "searching") searchingN++;
      else if (pl.status == "private room") roomN++;
    }
    for (a in accounts)
    {
      var n = "" + a;
      if (onlineNames.indexOf(n.toLowerCase()) >= 0) continue;
      if (isBanned(n)) banned.push({name: n, state: "banned", status: "BANNED"});
      else offline.push({name: n, state: "offline", status: "offline"});
    }
    // banned names that dont show up in the account list
    for (b in bannedLower)
    {
      var found = false;
      for (en in banned) if (en.name.toLowerCase() == ("" + b).toLowerCase()) found = true;
      if (!found) banned.push({name: "" + b, state: "banned", status: "BANNED"});
    }
    offline.sort(function(x:Dynamic, y:Dynamic) {
      var a = x.name.toLowerCase();
      var b = y.name.toLowerCase();
      return a < b ? -1 : (a > b ? 1 : 0);
    });

    C.ownerAll = [];
    for (e in online) C.ownerAll.push(e);
    for (e in offline) C.ownerAll.push(e);
    for (e in banned) C.ownerAll.push(e);

    if (C.ownerStatsText != null)
    {
      C.ownerStatsText.text = online.length + " online (" + inMatchN + " in matches, " + searchingN + " searching, " + roomN + " in rooms)  |  "
        + offline.length + " offline  |  " + banned.length + " banned  |  " + C.ownerAll.length + " accounts  |  ping " + C.lastPing + "ms";
    }
    applyOwnerFilter(keepName);
    if (C.ownerConfirm == "") ownerStatus(C.ownerEntries.length + " shown. K kick, B ban, U unban");
  }

  /** filter + search on top of the full list */
  public function applyOwnerFilter(keepName:String):Void
  @:privateAccess
  {
    if (keepName == null && C.ownerSel < C.ownerEntries.length) keepName = C.ownerEntries[C.ownerSel].name;
    var want = C.OWNER_FILTERS[C.ownerFilter].toLowerCase();
    var q = C.ownerSearch.toLowerCase();
    C.ownerEntries = [];
    for (en in C.ownerAll)
    {
      if (want != "all" && en.state != want) continue;
      if (q != "" && en.name.toLowerCase().indexOf(q) < 0) continue;
      C.ownerEntries.push(en);
    }
    C.ownerSel = 0;
    for (i in 0...C.ownerEntries.length) if (C.ownerEntries[i].name == keepName) (C.ownerSel = i);
    refreshOwnerButtons();
    renderOwnerList();
  }

  public function renderOwnerList():Void
  @:privateAccess
  {
    // keep the selected one on screen
    if (C.ownerSel < C.ownerScroll) (C.ownerScroll = C.ownerSel);
    if (C.ownerSel >= C.ownerScroll + C.OWNER_ROWS) (C.ownerScroll = C.ownerSel - C.OWNER_ROWS + 1);
    var maxScroll = C.ownerEntries.length - C.OWNER_ROWS;
    if (maxScroll < 0) maxScroll = 0;
    if (C.ownerScroll > maxScroll) (C.ownerScroll = maxScroll);
    if (C.ownerScroll < 0) (C.ownerScroll = 0);

    for (i in 0...C.ownerRows.length)
    {
      var row = C.ownerRows[i];
      var idx = C.ownerScroll + i;
      if (idx >= C.ownerEntries.length)
      {
        row.visible = i == 0 && C.ownerEntries.length == 0;
        if (row.visible)
        {
          row.text = C.ownerAll.length == 0 ? "  loading..." : "  nobody matches that";
          row.color = 0xFFBBBBBB;
          row.alpha = 0.7;
        }
        continue;
      }
      var en = C.ownerEntries[idx];
      row.visible = true;
      row.text = (idx == C.ownerSel ? "> " : "  ") + (idx + 1) + ". " + en.name + "   (" + en.status + ")";
      row.color = en.state == "banned" ? 0xFFFF6666 : (en.state == "online" ? 0xFF7CFF7C : 0xFFBBBBBB);
      row.alpha = idx == C.ownerSel ? 1.0 : 0.7;
    }
    C.upBtn.alpha = C.ownerScroll > 0 ? 1.0 : 0.3;
    C.downBtn.alpha = C.ownerScroll + C.OWNER_ROWS < C.ownerEntries.length ? 1.0 : 0.3;
  }

  public function ownerMove(by:Int):Void
  @:privateAccess
  {
    if (C.ownerEntries.length == 0) return;
    C.ownerSel = C.ownerSel + (by);
    if (C.ownerSel < 0) (C.ownerSel = 0);
    if (C.ownerSel > C.ownerEntries.length - 1) (C.ownerSel = C.ownerEntries.length - 1);
    C.ownerConfirm = "";
    renderOwnerList();
  }

  /** dangerous stuff needs 2 presses */
  public function ownerConfirmed(action:String, ask:String):Bool
  @:privateAccess
  {
    if (C.ownerConfirm == action && C.ownerConfirmTime > 0) return true;
    C.ownerConfirm = action;
    C.ownerConfirmTime = 3;
    M_Screens.uiSound("scrollMenu", 1.0);
    ownerStatus(ask);
    return false;
  }

  public function ownerDo(action:String):Void
  @:privateAccess
  {
    if (C.ownerSel >= C.ownerEntries.length) return;
    var en = C.ownerEntries[C.ownerSel];
    if (action == "admin_kick" && en.state != "online")
    {
      ownerStatus(en.name + " isnt online, cant kick");
      return;
    }
    if (action == "admin_unban" && en.state != "banned")
    {
      ownerStatus(en.name + " isnt banned");
      return;
    }
    if (action == "admin_ban" && en.state == "banned")
    {
      ownerStatus(en.name + " is already banned");
      return;
    }
    if (action == "admin_ban" && !ownerConfirmed("ban:" + en.name, "press BAN again to ban " + en.name)) return;
    C.ownerConfirm = "";
    M_Screens.uiSound("confirmMenu", 1.0);
    ownerStatus("...");
    M_Network.send({t: action, name: en.name});
  }

  public function ownerKickAll():Void
  @:privateAccess
  {
    var me = M_Network.getName().toLowerCase();
    var targets:Array<Dynamic> = [];
    for (pl in C.ownerPlayers)
    {
      var n = "" + pl.name;
      if (n.toLowerCase() != me) targets.push(n);
    }
    if (targets.length == 0)
    {
      ownerStatus("nobody else is online");
      return;
    }
    if (!ownerConfirmed("kickall", "press KICK ALL again to kick " + targets.length + " players")) return;
    C.ownerConfirm = "";
    M_Screens.uiSound("confirmMenu", 1.0);
    for (n in targets) M_Network.send({t: "admin_kick", name: n});
    ownerAddLog("kicked everyone (" + targets.length + ")");
    ownerStatus("kicking " + targets.length + " players...");
  }

  public function ownerCopyName():Void
  @:privateAccess
  {
    if (C.ownerSel >= C.ownerEntries.length) return;
    var n = C.ownerEntries[C.ownerSel].name;
    try
    {
      ClipboardUtil.setClipboard(n);
      ownerStatus("copied " + n);
    }
    catch (e:Dynamic)
    {
      ownerStatus("couldnt copy");
    }
    M_Screens.uiSound("confirmMenu", 1.0);
  }

  public function updateOwner(elapsed:Float):Void
  @:privateAccess
  {
    if (C.infoOpen)
    {
      M_Colors.updateInfo();
      return;
    }
    if (C.loginOpen)
    {
      M_Screens3.updateLogin(elapsed);
      return;
    }
    if (M_Screens.backPressed())
    {
      M_Screens.uiSound("cancelMenu", 1.0);
      M_Network.disconnect();
      M_Network.goScreen("menu");
      return;
    }
    C.ownerClock = C.ownerClock + (elapsed);
    if (C.ownerConfirmTime > 0)
    {
      C.ownerConfirmTime = C.ownerConfirmTime - (elapsed);
      if (C.ownerConfirmTime <= 0 && C.ownerConfirm != "")
      {
        C.ownerConfirm = "";
        ownerStatus("cancelled");
      }
    }
    C.ownerTimer = C.ownerTimer + (elapsed);
    if (C.ownerTimer > 3 && C.connected)
    {
      C.ownerTimer = 0;
      M_Network.send({t: "admin_list"});
      refreshOwnerLog();
    }
    if (FlxG.keys.anyJustPressed([38, 87])) ownerMove(-1);
    if (FlxG.keys.anyJustPressed([40, 83])) ownerMove(1);
    if (FlxG.keys.anyJustPressed([33])) ownerMove(-C.OWNER_ROWS); // page up
    if (FlxG.keys.anyJustPressed([34])) ownerMove(C.OWNER_ROWS); // page down
    if (FlxG.keys.anyJustPressed([36])) ownerMove(-99999); // home
    if (FlxG.keys.anyJustPressed([35])) ownerMove(99999); // end
    if (M_Screens.clicked(C.upBtn)) ownerMove(-C.OWNER_ROWS);
    if (M_Screens.clicked(C.downBtn)) ownerMove(C.OWNER_ROWS);
    for (i in 0...C.ownerRows.length)
    {
      if (M_Screens.clicked(C.ownerRows[i]) && C.ownerScroll + i < C.ownerEntries.length)
      {
        if (C.ownerSel == C.ownerScroll + i)
        {
          // tapped the selected one again: open their info
          M_Colors.openInfo("" + C.ownerEntries[C.ownerSel].name);
          return;
        }
        C.ownerSel = C.ownerScroll + i;
        C.ownerConfirm = "";
        renderOwnerList();
      }
    }
    if (M_Screens.clicked(C.filterBtn) || FlxG.keys.anyJustPressed([70])) // F
    {
      C.ownerFilter = (C.ownerFilter + 1) % C.OWNER_FILTERS.length;
      FunkinSound.playOnce(Paths.sound("scrollMenu"), 0.5);
      applyOwnerFilter(null);
      return;
    }
    if (M_Screens.clicked(C.searchBtn) || FlxG.keys.anyJustPressed([191])) // /
    {
      M_Screens2.openPopup("search", false);
      return;
    }
    if (M_Screens.clicked(C.serverBtn) || FlxG.keys.anyJustPressed([9])) // TAB
    {
      M_Screens.uiSound("confirmMenu", 1.0);
      M_Network.goScreen("oserver");
      return;
    }
    if ((M_Screens.clicked(C.infoBtn) || FlxG.keys.anyJustPressed([73])) && C.ownerSel < C.ownerEntries.length) // I
    {
      M_Screens.uiSound("confirmMenu", 1.0);
      M_Colors.openInfo("" + C.ownerEntries[C.ownerSel].name);
      return;
    }
    if (M_Screens.clicked(C.announceBtn) || FlxG.keys.anyJustPressed([78])) // N
    {
      M_Screens2.openPopup("announce", false);
      return;
    }
    if (M_Screens.clicked(C.copyNameBtn) || FlxG.keys.anyJustPressed([67])) ownerCopyName(); // C
    else if (M_Screens.clicked(C.kickAllBtn)) ownerKickAll();
    else if (M_Screens.clicked(C.kickBtn) || FlxG.keys.anyJustPressed([75])) ownerDo("admin_kick"); // K
    else if (M_Screens.clicked(C.banBtn) || FlxG.keys.anyJustPressed([66])) ownerDo("admin_ban"); // B
    else if (M_Screens.clicked(C.unbanBtn) || FlxG.keys.anyJustPressed([85])) ownerDo("admin_unban"); // U
  }

  /**
   * erect stages (like ugh erect) put a rim light shader on the characters. some versions cant load gf's mask
   * picture, then the whole gf gets painted yellow. if the mask is missing turn the mask off (normal rim light)
   */
  public function fixBrokenMasks():Void
  @:privateAccess
  {
    var play = PlayState.instance;
    if (play == null || play.currentStage == null) return;
    var chars:Array<Dynamic> = [];
    try { chars.push(play.currentStage.getGirlfriend()); } catch (e:Dynamic) {}
    try { chars.push(play.currentStage.getBoyfriend()); } catch (e:Dynamic) {}
    try { chars.push(play.currentStage.getDad()); } catch (e:Dynamic) {}
    for (c in chars)
    {
      if (c == null) continue;
      try
      {
        var sh:Dynamic = c.shader;
        if (sh != null && sh.useAltMask == true)
        {
          var img:Dynamic = sh.altMaskImage;
          var bad = img == null;
          if (!bad) { try { bad = img.width <= 0; } catch (e2:Dynamic) { bad = true; } }
          if (bad) { sh.useAltMask = false; trace("FNFOnline: mask missing, turned it off"); }
        }
      }
      catch (e:Dynamic) {}
    }
  }

  /**
   * some versions fail to build parts of a stage (like the ugh erect background) and u get a black void.
   * read the stage file ourselves and put back any plain picture prop thats missing
   */
  public function fixMissingProps():Void
  @:privateAccess
  {
    var play = PlayState.instance;
    if (play == null || play.currentStage == null) return;
    var stage:Dynamic = play.currentStage;
    var id:String = null;
    try { id = "" + play.currentStageId; } catch (e:Dynamic) {}
    if (id == null || id == "" || id == "null") { try { id = "" + stage.id; } catch (e:Dynamic) {} }
    if (id == null || id == "" || id == "null") return;
    var data:Dynamic = null;
    try
    {
      var path = Paths.json("stages/" + id);
      if (!Assets.exists(path)) return;
      data = Json.parse(Assets.getText(path));
    }
    catch (e:Dynamic) { return; }
    if (data == null || data.props == null) return;
    var props:Array<Dynamic> = data.props;
    // only when the stage really failed: if ANY of its props is there, leave it alone
    for (pr in props)
    {
      try
      {
        if (pr.name != null && stage.getNamedProp(pr.name) != null) return;
      }
      catch (e:Dynamic)
      {
        return;
      }
    }
    var added = 0;
    for (pr in props)
    {
      try
      {
        var name:String = pr.name;
        var asset:String = pr.assetPath;
        var animated = pr.animType != null || (pr.animations != null && pr.animations.length > 0);
        var exists = true;
        if (name != null) { try { exists = stage.getNamedProp(name) != null; } catch (e2:Dynamic) { exists = true; } }
        if (!exists && !animated && asset != null && asset.charAt(0) != "#")
        {
          var spr = new FunkinSprite();
          if (M_Screens.safeLoad(spr, asset))
          {
            var pos:Array<Dynamic> = pr.position;
            if (pos != null && pos.length >= 2) { spr.x = pos[0]; spr.y = pos[1]; }
            if (pr.scale != null)
            {
              var sc:Dynamic = pr.scale;
              var isArr = false;
              try { isArr = sc.length != null && sc.length >= 2; } catch (e4:Dynamic) { isArr = false; }
              if (isArr) spr.scale.set(sc[0], sc[1]);
              else spr.scale.set(sc, sc);
              spr.updateHitbox();
            }
            if (pr.scroll != null) spr.scrollFactor.set(pr.scroll[0], pr.scroll[1]);
            if (pr.alpha != null) spr.alpha = pr.alpha;
            if (pr.flipX == true) spr.flipX = true;
            if (pr.flipY == true) spr.flipY = true;
            spr.antialiasing = pr.isPixel != true;
            spr.zIndex = pr.zIndex != null ? pr.zIndex : 0;
            var ok = false;
            try { stage.addProp(spr, name); ok = true; } catch (e3:Dynamic) {}
            if (!ok) stage.add(spr);
            added++;
          }
        }
      }
      catch (e:Dynamic) {}
    }
    if (added > 0)
    {
      try { stage.refresh(); } catch (e:Dynamic) {}
      trace("FNFOnline: put back " + added + " missing stage props");
    }
  }

  /** true while a video or dialogue cutscene is running */
  public function cutscenePlaying(play:Dynamic):Bool
  @:privateAccess
  {
    try
    {
      if (play.currentConversation != null) return true;
    }
    catch (e:Dynamic) {}
    try
    {
      var vc:Dynamic = Type.resolveClass("funkin.play.cutscene.VideoCutscene");
      if (vc != null && vc.isPlaying()) return true;
    }
    catch (e:Dynamic) {}
    return false;
  }

  /** say "ready" only once the song is really about to start (after the cutscene) */
  public function updateReady(play:Dynamic, elapsed:Float):Void
  @:privateAccess
  {
    if (!C.wantReady || C.localReady) return;
    C.readyWait = C.readyWait + (elapsed);
    if (C.readyWait < 120) // safety: never get stuck here forever
    {
      if (cutscenePlaying(play)) return;
      // a cutscene took over the start: wait till its script starts the countdown again
      var cutsceneClaimed = false;
      try
      {
        cutsceneClaimed = play.isInCutscene == true;
      }
      catch (e:Dynamic) {}
      if (cutsceneClaimed && C.countdownCalls < 2) return;
      if (!cutsceneClaimed && C.readyWait < 0.4) return; // give song scripts a moment to start their cutscene
    }
    C.localReady = true;
    M_Network.relay({type: "ready"});
    tryStart();
  }

  public function tryStart():Void
  @:privateAccess
  {
    if (C.allowedToStart || !C.localReady) return;
    if (C.opponentReady || C.opponentLeft) (C.startPending = true);
  }

  public function setupPlay():Void
  @:privateAccess
  {
    C.setupDone = true;
    C.lastScoreSent = ""; // new song: always send the first score
    var play = PlayState.instance;
    // (picked characters go in the chart before the song loads, see putPickedCharsInChart. the old
    // "swap after the stage is built" hid bf when the new one couldnt draw on some phones, so its off)
    (C.origBf = null);
    C.origDad = null;
    try
    {
      C.origBf = play.currentStage.getBoyfriend();
      C.origDad = play.currentStage.getDad();
    }
    catch (e:Dynamic) {}

    if (C.swapped)
    {
      // characters pick who sings by type, so swap them and dad sings ur notes
      var bf = play.currentStage.getBoyfriend();
      var dad = play.currentStage.getDad();
      if (bf != null && dad != null)
      {
        var tmp = bf.characterType;
        bf.characterType = dad.characterType;
        dad.characterType = tmp;
      }

      // pc: ur arrows go on the left where dad's usually are
      // phones keep the normal layout, the touch buttons are tied to it
      if (!FlxG.onMobile)
      {
        var px = play.playerStrumline.x;
        play.playerStrumline.x = play.opponentStrumline.x;
        play.opponentStrumline.x = px;
      }

    }

    if (C.party) M_Profile.partySetup(play);

    // health bar shows WHO IS AHEAD IN POINTS (not ur own health). we drive it + the icons ourselves
    (C.healthView = {v: 1.0});
    try
    {
      play.healthBar.parent = C.healthView;
      play.healthBar.parentVariable = "v";
    }
    catch (e:Dynamic) {}
    if (play.iconP1 != null) play.iconP1.autoUpdate = false;
    if (play.iconP2 != null) play.iconP2.autoUpdate = false;

    C.vsText = M_Screens.makeText(8, "", 22);
    if (FlxG.onMobile && play.healthBar != null)
    {
      // phones have the health bar at the top, put the scores under its left half
      C.vsText.fieldWidth = play.healthBar.width / 2;
      cast(C.vsText, FlxText).alignment = "left";
      C.vsText.x = play.healthBar.x;
      C.vsText.y = play.healthBar.y + 40;
    }
    C.vsText.cameras = [play.camHUD];
    play.add(C.vsText);
    refreshVs();

    C.waitText = M_Screens.makeText(FlxG.height / 2 - 40, "WAITING FOR " + C.match.opponent.toUpperCase() + "...", 40);
    C.waitText.cameras = [play.camHUD];
    play.add(C.waitText);
    play.camHUD.visible = true;
    M_Stickers.setupStickers(play);
    M_Stickers.setupEmotes(play);
  }

  public function updatePlay(elapsed:Float):Void
  @:privateAccess
  {
    var play = PlayState.instance;
    if (play == null) return;

    updateReady(play, elapsed);
    if (C.startPending && !cutscenePlaying(play)) // never start over a cutscene thats still playing
    {
      C.startPending = false;
      C.allowedToStart = true;
      if (C.waitText != null && !C.opponentLeft) C.waitText.visible = false;
      M_Colors.applyRules(play);
      play.startCountdown();
      M_Colors.startKeyHint(play);
    }

    updateMatchHealth(play, elapsed);
    updateLeaveAsk();
    M_Colors.checkBotplayInSong(play);
    M_Colors.updateKeyHint(play, elapsed);
    if (C.party) M_Profile.updatePartyLanes(play);
    try
    {
      M_Stickers.updateStickers(play, elapsed);
      M_Stickers.updateEmotes(play, elapsed);
    }
    catch (e:Dynamic)
    {
      C.stickerBtn = null; // something broke, turn stickers off for this song
    }
    if (C.allowedToStart) updateRemoteArrows(play);

    if (!C.allowedToStart || C.opponentLeft) return;
    C.sendTimer = C.sendTimer + (elapsed);
    if (C.sendTimer >= 0.5)
    {
      C.sendTimer = 0;
      sendScore();
    }
    C.scoreAge = C.scoreAge + (elapsed);
    C.vsTimer = C.vsTimer + (elapsed);
    if (C.vsTimer >= 0.25)
    {
      C.vsTimer = 0;
      refreshVs();
    }
  }

  /** send my score if it changed, or every 2 sec anyway (for whoever started watching late) */
  public function sendScore():Void
  @:privateAccess
  {
    var data = {type: "score", score: myScore(), misses: myMisses(), acc: M_Chat.myAcc(), combo: M_Chat.myCombo()};
    var key = data.score + "|" + data.misses + "|" + data.acc + "|" + data.combo;
    if (key == C.lastScoreSent && C.scoreAge < 2) return;
    C.lastScoreSent = key;
    C.scoreAge = 0;
    M_Network.relay(data);
  }

  /** health bar = share of the points. bigger side = whos winning rn */
  public function updateMatchHealth(play:Dynamic, elapsed:Float):Void
  @:privateAccess
  {
    if (C.healthView == null || play.healthBar == null) return;
    var mine:Float = myScore();
    var theirs:Float = C.opponentScore;
    if (mine < 0) mine = 0;
    if (theirs < 0) theirs = 0;
    // my share of all points: 1 = tied, up to 2 = way ahead, down to 0 = way behind
    var share:Float = (mine + theirs) > 0 ? 2 * mine / (mine + theirs) : 1.0;
    if (C.opponentLeft && !C.opponentFinished) share = 2.0;
    if (share < 0.05) share = 0.05;
    if (share > 1.95) share = 1.95;
    C.shownShare = C.shownShare + ((share - C.shownShare) * Math.min(1, elapsed * 6)); // smooth it out

    // bf owns the right (green) side, dad the left side
    var bfShare:Float = C.swapped ? 2 - C.shownShare : C.shownShare;
    C.healthView.v = bfShare;
    play.healthBar.value = bfShare;

    // same spots the game uses: bf right of the split, dad left of it
    var bar = play.healthBar;
    var split = bar.x + bar.width * ((100 - bar.value * 50) * 0.01);
    var bfIcon = play.iconP1;
    var dadIcon = play.iconP2;
    if (bfIcon != null)
    {
      bfIcon.x = split - 26;
      bfIcon.y = bar.y - (bfIcon.height / 2);
      bfIcon.updateHealthIcon(bfShare);
    }
    if (dadIcon != null)
    {
      dadIcon.x = split - (dadIcon.width - 26);
      dadIcon.y = bar.y - (dadIcon.height / 2);
      dadIcon.updateHealthIcon(2 - bfShare);
    }
  }

  public function myScore():Int
  @:privateAccess
  {
    if (PlayState.instance == null) return 0;
    return Std.int(PlayState.instance.songScore);
  }

  public function myMisses():Int
  @:privateAccess
  {
    return Highscore.tallies.missed;
  }

  public function refreshVs():Void
  @:privateAccess
  {
    if (C.vsText == null || C.match == null) return;
    var opp = C.opponentLeft ? "LEFT" : C.opponentScore + "  " + C.opponentAcc + "%  " + C.opponentCombo + "x";
    if (C.serverDown && !C.opponentFinished) opp = "??? (server down)";
    var oppName = C.match.opponent + (C.oppProfile != null && C.oppProfile.owner == true ? " [OWNER]" : "") + M_Chat.badgeTag(C.oppProfile);
    var line:String = "YOU " + myScore() + "  " + M_Chat.myAcc() + "%  " + M_Chat.myCombo() + "x\n" + oppName + " " + opp;
    if (C.party) line = M_Profile.partyVsText();
    var rl = M_Colors.rulesLabel(C.matchRules);
    if (rl != "") line += "\n" + rl;
    if (C.reconnecting) line += "\nreconnecting...";
    if (C.vsText.text != line) C.vsText.text = line;
  }

  /** the game hides the touch arrows + pause button (and stops the countdown) before asking us. put it all back */
  public function undoPauseUI():Void
  @:privateAccess
  {
    var play:Dynamic = PlayState.instance;
    if (play == null) return;
    try
    {
      if (play.hitbox != null && !play.startingSong) play.hitbox.visible = true;
    }
    catch (e:Dynamic) {}
    try
    {
      play.tweenPauseButtonIn();
    }
    catch (e:Dynamic) {}
    try
    {
      Countdown.resumeCountdown();
    }
    catch (e:Dynamic) {}
  }

  public function openLeaveAsk():Void
  @:privateAccess
  {
    var play = PlayState.instance;
    if (play == null) return;
    C.leaveAsk = true;
    var dim = new FlxSprite();
    dim.makeGraphic(FlxG.width, FlxG.height, 0x88000000);
    var q = M_Screens.makeText(FlxG.height * 0.3, "LEAVE THE MATCH?\n(u lose)", 40);
    C.leaveYes = M_Screens.bigText(0, FlxG.height * 0.55, "YES");
    C.leaveYes.x = FlxG.width / 2 - C.leaveYes.width - 80;
    C.leaveNo = M_Screens.bigText(0, FlxG.height * 0.55, "NO");
    C.leaveNo.x = FlxG.width / 2 + 80;
    C.leaveParts = [dim, q, C.leaveYes, C.leaveNo];
    for (p in C.leaveParts)
    {
      p.cameras = [play.camHUD];
      play.add(p);
    }
  }

  public function closeLeaveAsk():Void
  @:privateAccess
  {
    C.leaveAsk = false;
    var play = PlayState.instance;
    for (p in C.leaveParts)
    {
      if (play != null) play.remove(p, true);
      p.destroy();
    }
    C.leaveParts = [];
  }

  public function updateLeaveAsk():Void
  @:privateAccess
  {
    if (!C.leaveAsk) return;
    if (M_Screens.clicked(C.leaveYes) || FlxG.keys.anyJustPressed([89])) // Y
    {
      closeLeaveAsk();
      M_Screens.uiSound("cancelMenu", 1.0);
      M_Stickers.leaveMatch();
      C.noticeMsg = "u left the match";
      M_Network.goScreen("menu");
    }
    else if (M_Screens.clicked(C.leaveNo) || FlxG.keys.anyJustPressed([78])) // N
    {
      closeLeaveAsk();
    }
  }
}
