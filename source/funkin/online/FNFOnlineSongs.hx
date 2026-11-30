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

// SONGS
// matching up + picking a song + sending mods to the other player.
//
// onMatched() = a match was found, sets everything up
// startSong() / launchSong() = actually opens the song
// startPickTimer() = the timer for picking a song
// buildWait() = waiting screen (has the loading screen pic)
// findSong() = finds the song the other person picked in ur game
// sendMyMod() + upNext() = sending ur mod to the other player file by file
//
// sections in here: songs

class FNFOnlineSongs
{
  public function new() {}

  // links to the main file (C = all the shared variables) and the other parts
  public var C:FNFOnline = null;
  public var M_Chat:FNFOnlineChat = null;
  public var M_Network:FNFOnlineNetwork = null;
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
    M_Network = C.M_Network;
    M_Screens = C.M_Screens;
    M_Screens2 = C.M_Screens2;
    M_Screens3 = C.M_Screens3;
    M_Stickers = C.M_Stickers;
  }


  public function startPickTimer(seconds:Float):Void
  @:privateAccess
  {
    if (C.pickTimerText != null)
    {
      try
      {
        C.pickTimerText.visible = false;
      }
      catch (e:Dynamic) {}
    }
    C.pickTimeLeft = seconds;
    C.pickTimerCam = null;
    C.pickTimerText = M_Screens.makeText(12, "", 32);
    C.onlineState.add(C.pickTimerText);
    refreshPickTimer();
  }

  /** the songs real name for messages, falls back to its id */
  public function songDisplayName(p:Dynamic):String
  @:privateAccess
  {
    try
    {
      var song = findSong(p);
      if (song != null)
      {
        var d = song.getDifficulty(p.diff, p.variation);
        if (d != null && d.songName != null) return "" + d.songName;
        if (song.songName != null) return "" + song.songName;
      }
    }
    catch (e:Dynamic) {}
    return p.song;
  }

  /** open freeplay like the game does (main menu + freeplay on top). keepTimer = dont reset the 1:30 */
  public function goPick(?keepTimer:Bool):Void
  @:privateAccess
  {
    if (C.party)
    {
      for (i in 0...C.partyN) C.pPickOk[i] = false;
      C.partySending = false;
    }
    C.picking = true;
    C.pickHost = null;
    C.pickTimerText = null;
    C.pickTimerCam = null;
    if (keepTimer != true) (C.pickTimeLeft = C.PICK_TIME);
    C.pickStateAge = 0;
    C.busy = true;
    C.onlineState = null;
    C.screenName = "";
    // same prep the main menu does before freeplay: freeplay has its own transition,
    // the normal one would open on top and throw freeplay out
    try
    {
      FlxTransitionableState.skipNextTransIn = true;
      FlxTransitionableState.skipNextTransOut = true;
    }
    catch (e:Dynamic) {}
    try
    {
      FreeplayState.CUTOUT_WIDTH = FullScreenScaleMode.gameCutoutSize.x / 1.5;
    }
    catch (e:Dynamic) {}
    M_Network.leaveFreeplayClean();
    FlxG.switchState(function() {
      return FreeplayState.build({character: FreeplayState.rememberedCharacterId});
    });
  }

  /** runs every frame while picking: in freeplay, character select, anywhere */
  public function updatePicking(elapsed:Float):Void
  @:privateAccess
  {
    C.pickStateAge = C.pickStateAge + (elapsed);
    var st = FlxG.state;
    var sub = st.subState;

    // freeplay gone (character select etc): its timer text got deleted with it, let go of it
    var onFreeplay = sub != null && Std.isOfType(sub, FreeplayState);
    if (!onFreeplay && C.pickHost != null)
    {
      C.pickHost = null;
      C.pickTimerText = null;
      C.pickTimerCam = null;
    }

    // timer text on a camera above freeplay (made again after character select etc)
    if (onFreeplay && C.pickHost != sub)
    {
      C.pickHost = sub;
      try
      {
        C.pickTimerCam = new FlxCamera();
        C.pickTimerCam.bgColor = 0x00000000;
        FlxG.cameras.add(C.pickTimerCam, false);
        C.pickTimerText = M_Screens.makeText(12, "", 32);
        C.pickTimerText.cameras = [C.pickTimerCam];
        sub.add(C.pickTimerText);
      }
      catch (e:Dynamic) {}
    }

    if (onFreeplay) M_Chat.filterFreeplay(sub);
    updatePickTimer(elapsed);
    if (!C.picking) return;

    // backed out of freeplay (main menu with nothing on top) = left the match
    if (C.pickStateAge > 3 && Std.isOfType(st, MainMenuState) && sub == null)
    {
      C.picking = false;
      M_Stickers.leaveMatch();
      C.noticeMsg = "u left the match";
      M_Network.goScreen("menu");
    }
  }

  public function stopPickTimer():Void
  @:privateAccess
  {
    C.pickTimeLeft = -1;
    if (C.pickTimerText != null) C.pickTimerText.visible = false;
  }

  public function refreshPickTimer():Void
  @:privateAccess
  {
    if (C.pickTimerText == null) return;
    if (!C.pickTimerText.exists)
    {
      // got deleted with its screen
      (C.pickTimerText = null);
      return;
    }
    // the waiting side gets 5 extra seconds so the pickers timeout message gets there first
    var shown = (C.match != null && C.match.side == "dad") ? C.pickTimeLeft - 5 : C.pickTimeLeft;
    if (shown < 0) shown = 0;
    var secs = Std.int(Math.ceil(shown));
    var m = Std.int(secs / 60);
    var r = secs % 60;
    C.pickTimerText.text = "time to pick: " + m + ":" + (r < 10 ? "0" : "") + r;
    if (C.pickNoteTime > 0 && C.pickNote != "") C.pickTimerText.text += "\n" + C.pickNote;
    C.pickTimerText.color = shown <= 15 ? 0xFFFF5555 : 0xFFFFFFFF;
  }

  public function updatePickTimer(elapsed:Float):Void
  @:privateAccess
  {
    if (C.pickTimeLeft < 0) return;

    C.pickTimeLeft = C.pickTimeLeft - (elapsed);
    if (C.pickNoteTime > 0) (C.pickNoteTime = C.pickNoteTime - (elapsed));
    try
    {
      refreshPickTimer();
    }
    catch (e:Dynamic)
    {
      C.pickTimerText = null;
    }
    if (C.pickTimeLeft > 0) return;
    C.pickTimeLeft = -1;

    if (C.match.side == "bf")
    {
      // picker ran out of time: tell the other player, both go back
      M_Network.relay({type: "pick_timeout"});
      C.picking = false;
      M_Stickers.leaveMatch();
      C.noticeMsg = "u didnt choose a song in time";
    }
    else
    {
      // backup in case the picker froze or crashed
      var who = C.match.opponent;
      M_Stickers.leaveMatch();
      C.noticeMsg = who + " didnt choose a song in time";
    }
    M_Screens.uiSound("cancelMenu", 1.0);
    M_Network.goScreen("menu");
  }

  public function buildPick():Void
  @:privateAccess
  {
    C.picking = true;
    C.waitText0 = "pick a song!";
    buildWait();
    // freeplay opens a moment later (see updateWait): opening it while the screen
    // transition is still running gets it thrown out and crashes its timers
    (C.freeplayPending = true);
    C.freeplayDelay = 0;
    startPickTimer(C.PICK_TIME);
  }

  public function openFreeplayNow():Void
  @:privateAccess
  {
    C.freeplayPending = false;
    // open the real freeplay menu on top, we grab the song when u hit enter on it
    C.onlineState.persistentDraw = true;
    C.onlineState.persistentUpdate = false;
    try
    {
      C.onlineState.openSubState(new FreeplayState({character: FreeplayState.rememberedCharacterId}));
    }
    catch (e:Dynamic)
    {
      C.picking = false;
      waitStatus("couldnt open freeplay: " + e);
    }
  }

  /** looks thru the mods folder for the mod that has this song (null = base game song) */
  /** every mod folder: the mods folder listing + what the game itself says is installed */
  public function modFolders():Array<Dynamic>
  @:privateAccess
  {
    var out:Array<Dynamic> = []; // {dir, path}
    var seen:Array<String> = [];
    try
    {
      for (dir in FileUtil.readDir("mods"))
      {
        if ((dir == "FNFOnline" || dir == "FNFOnlineAdmin") || !FileUtil.directoryExists("mods/" + dir)) continue;
        out.push({dir: dir, path: "mods/" + dir});
        seen.push(dir.toLowerCase());
      }
    }
    catch (e:Dynamic) {}
    try
    {
      for (m in PolymodHandler.getAllMods())
      {
        var dir:String = null;
        var path:String = null;
        try
        {
          dir = m.dirName;
        }
        catch (e:Dynamic) {}
        try
        {
          path = m.modPath;
        }
        catch (e:Dynamic) {}
        if (dir == null) dir = m.id;
        if (dir == null || (dir == "FNFOnline" || dir == "FNFOnlineAdmin") || seen.indexOf(("" + dir).toLowerCase()) >= 0) continue;
        if (path == null || path == "") path = "mods/" + dir;
        out.push({dir: "" + dir, path: "" + path});
        seen.push(("" + dir).toLowerCase());
      }
    }
    catch (e:Dynamic) {}
    return out;
  }

  public function modHasSong(path:String, songId:String):Bool
  @:privateAccess
  {
    try
    {
      if (FileUtil.directoryExists(path + "/data/songs/" + songId)) return true;
      // different upper/lower case (phones care, windows doesnt)
      var low = songId.toLowerCase();
      if (FileUtil.directoryExists(path + "/data/songs"))
      {
        for (d in FileUtil.readDir(path + "/data/songs"))
          if (("" + d).toLowerCase() == low) return true;
      }
    }
    catch (e:Dynamic) {}
    return false;
  }

  /** looks thru the mods for the one that has this song (null = base game song) */
  public function findModForSong(songId:String):Dynamic
  @:privateAccess
  {
    if (songId == null) return null;
    for (f in modFolders())
    {
      if (!modHasSong(f.path, songId)) continue;
      var meta:Dynamic = null;
      try
      {
        meta = FileUtil.readJSONFromPath(f.path + "/_polymod_meta.json");
      }
      catch (e:Dynamic) {}
      var title = f.dir;
      var version = "";
      var homepage = "";
      if (meta != null)
      {
        if (meta.title != null) title = meta.title;
        if (meta.mod_version != null) version = "" + meta.mod_version;
        if (meta.homepage != null) homepage = "" + meta.homepage;
      }
      return {id: f.dir, path: f.path, title: title, version: version, gbId: gameBananaId(homepage)};
    }
    return null;
  }

  public function gameBananaId(url:String):Dynamic
  @:privateAccess
  {
    if (url == null) return null;
    var i = url.indexOf("gamebanana.com/mods/");
    if (i < 0) return null;
    var rest = url.substr(i + 20);
    var digits = "";
    for (k in 0...rest.length)
    {
      var c = rest.charCodeAt(k);
      if (c < 48 || c > 57) break;
      digits += rest.charAt(k);
    }
    return digits.length > 0 ? Std.parseInt(digits) : null;
  }

  public function findSong(p:Dynamic):Dynamic
  @:privateAccess
  {
    if (p == null) return null;
    var song:Dynamic = null;
    try
    {
      song = SongRegistry.instance.fetchEntry(p.song, {variation: p.variation});
    }
    catch (e:Dynamic) {}
    if (song == null)
    {
      try
      {
        song = SongRegistry.instance.fetchEntry(p.song);
      }
      catch (e:Dynamic) {}
    }
    if (song == null) return null;
    try
    {
      if (song.getDifficulty(p.diff, p.variation) == null) return null;
    }
    catch (e:Dynamic) {}
    return song;
  }

  public function onOpponentPicked(data:Dynamic):Void
  @:privateAccess
  {
    stopPickTimer();
    clearManual();
    C.modPage = "";
    C.pick = {song: data.song, diff: data.diff, variation: data.variation, mod: data.mod, name: data.name};
    if (findSong(C.pick) != null)
    {
      M_Network.relay({type: "pick_ok"});
      waitStatus(C.match.opponent + " picked " + C.pick.song + "!");
      M_Network.later(1, function(t:Dynamic) {
        M_Screens3.startSong();
      });
      return;
    }
    if (C.pick.mod == null)
    {
      // their game didnt say what mod its from: ask it to look harder before calling it a base game song
      var nm = C.pick.name != null ? "" + C.pick.name : C.pick.song;
      waitStatus("checking what mod " + nm + " is from...");
      C.whichModWait = 10;
      M_Network.relay({type: "which_mod", song: C.pick.song});
      return;
    }
    askInstall(C.pick.mod);
  }

  /** its really a base game song we dont have (other game version): no kick, they just pick another one */
  public function missingBaseSong():Void
  @:privateAccess
  {
    C.whichModWait = -1;
    if (C.pick == null) return;
    var nm = C.pick.name != null ? "" + C.pick.name : C.pick.song;
    var diffNote = C.pick.variation != null && C.pick.variation != "default" ? " (" + C.pick.diff + ", " + C.pick.variation + ")" : " (" + C.pick.diff + ")";
    M_Network.relay({type: "pick_missing", name: nm + diffNote});
    C.pick = null;
    waitStatus("You don't have " + nm + diffNote + ".\nPlease update the game!\n\n" + C.match.opponent + " is picking another song...");
    startPickTimer(C.PICK_TIME + 5);
  }

  public function buildWait():Void
  @:privateAccess
  {
    C.askParts = [];
    C.manualParts = [];
    C.asking = false;
    C.loadingImg = null;
    var showLoading:Bool = C.screenName == "wait" && C.match != null && C.match.side == "dad" && C.pick == null && !C.inMatch;
    if (showLoading)
    {
      var li = new FlxSprite();
      M_Screens2.loadEq();
      if (M_Screens.safeLoad(li, M_Screens2.loadImageKey(C.myLoadEq)) || M_Screens.safeLoad(li, "online/loading"))
      {
        var k:Float = Math.max(FlxG.width / li.frameWidth, FlxG.height / li.frameHeight);
        li.scale.set(k, k);
        li.updateHitbox();
        li.screenCenter();
        li.antialiasing = true;
        li.cameras = [FlxG.camera];
        C.onlineState.add(li);
        C.loadingImg = li;
      }
    }
    C.waitLabel = M_Screens.makeText(C.loadingImg != null ? M_Screens2.visBottom() - 90 : FlxG.height / 2 - 60, C.waitText0, 32);
    C.onlineState.add(C.waitLabel);
    M_Screens.addBackButton();
    C.pickTimeLeft = -1;
    C.pickTimerText = null;
    if (C.screenName == "wait" && C.match != null && C.match.side == "dad" && C.pick == null && !C.inMatch) startPickTimer(C.PICK_TIME + 5);
    if (C.shortcutPending != null)
    {
      showShortcutButtons();
      return;
    }
    // something already arrived while the screen was switching
    if (C.pick != null && !C.picking && C.match != null && C.match.side == "dad" && !C.installing && findSong(C.pick) == null && C.pick.mod != null) askInstall(C.pick.mod);
  }

  public function waitStatus(text:String):Void
  @:privateAccess
  {
    C.waitText0 = text;
    if (C.waitLabel != null && C.screenName == "wait") C.waitLabel.text = text;
  }

  public function askInstall(mod:Dynamic):Void
  @:privateAccess
  {
    if (C.screenName != "wait" || C.onlineState == null || C.asking) return;
    if (!canWriteMods() && !FlxG.onMobile)
    {
      // no point downloading anything, this device wont let us save it
      (C.modPage = mod.gbId != null ? "https://gamebanana.com/mods/" + mod.gbId : "");
      installFail("this device cant install mods by itself (" + mod.title + ")\nthe game blocks saving files here");
      return;
    }
    C.asking = true;
    M_Screens.uiSound("scrollMenu", 1.0);
    var v = (mod.version != null && mod.version.length > 0) ? " v" + mod.version : "";
    waitStatus(C.match.opponent + " picked a song from a mod u dont have:\n" + mod.title + v + "\n\nDo you want to install this mod?");
    C.yesBtn = M_Screens.bigText(0, FlxG.height * 0.68, "YES");
    C.yesBtn.x = FlxG.width / 2 - C.yesBtn.width - 80;
    C.noBtn = M_Screens.bigText(0, FlxG.height * 0.68, "NO");
    C.noBtn.x = FlxG.width / 2 + 80;
    C.onlineState.add(C.yesBtn);
    C.onlineState.add(C.noBtn);
    C.askParts = [C.yesBtn, C.noBtn];
  }

  public function clearAsk():Void
  @:privateAccess
  {
    for (p in C.askParts)
    {
      C.onlineState.remove(p, true);
      p.destroy();
    }
    C.askParts = [];
    C.asking = false;
  }

  public function updateWait(elapsed:Float):Void
  @:privateAccess
  {
    if (C.loadingImg != null && (C.pick != null || C.asking || C.inMatch))
    {
      C.loadingImg.visible = false;
      C.loadingImg = null;
      if (C.waitLabel != null) C.waitLabel.y = FlxG.height / 2 - 60;
    }
    updatePickTimer(elapsed);
    if (C.busy) return; // timed out and leaving
    if (C.whichModWait > 0)
    {
      C.whichModWait = C.whichModWait - (elapsed);
      if (C.whichModWait <= 0) missingBaseSong(); // old version picker never answered
    }
    if (C.freeplayPending)
    {
      // only runs once nothing else (like the transition) is on top of this screen
      (C.freeplayDelay = C.freeplayDelay + (elapsed));
      if (C.freeplayDelay > 0.15 && C.onlineState.subState == null) openFreeplayNow();
      return;
    }
    if (C.asking)
    {
      if (M_Screens.clicked(C.yesBtn) || FlxG.keys.anyJustPressed([89])) // Y
      {
        clearAsk();
        M_Screens.uiSound("confirmMenu", 1.0);
        requestModFromPicker();
        return;
      }
      if (M_Screens.clicked(C.noBtn) || FlxG.keys.anyJustPressed([78])) // N
      {
        // said no = leave the match
        clearAsk();
        M_Screens.uiSound("cancelMenu", 1.0);
        M_Network.relay({type: "pick_no"});
        M_Stickers.leaveMatch();
        M_Network.goScreen("menu");
        return;
      }
    }
    updateManual();
    if (C.waitingForPicker)
    {
      C.modWait = C.modWait + (elapsed);
      // no answer at all = they have an old version without sending, try GameBanana fast
      // they answered = theyre zipping/uploading, give them way longer between updates
      if (C.modWait > (C.pickerAcked ? 300 : 25))
      {
        // nothing from them, try GameBanana instead
        (C.waitingForPicker = false);
        startInstall(C.pick.mod);
      }
    }
    if (!C.installing && M_Screens.backPressed())
    {
      M_Screens.uiSound("cancelMenu", 1.0);
      C.manualParts = [];
      M_Stickers.leaveMatch();
      M_Network.goScreen("menu");
    }
  }

  public function requestModFromPicker():Void
  @:privateAccess
  {
    C.installing = true;
    C.waitingForPicker = true;
    C.pickerAcked = false;
    C.modWait = 0;
    C.modPage = "";
    C.manualParts = [];
    waitStatus("asking " + C.match.opponent + " for the mod...");
    M_Network.relay({type: "need_mod"});
  }

  public function safeName(text:String):String
  @:privateAccess
  {
    var out = "";
    for (i in 0...text.length)
    {
      var c = text.charCodeAt(i);
      var ok = (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 45 || c == 46 || c == 95;
      out += ok ? text.charAt(i) : "_";
    }
    return out.length > 60 ? out.substr(0, 60) : out;
  }

  public function modFolderName(mod:Dynamic):String
  @:privateAccess
  {
    return installFolder(mod);
  }

  /** folder to install into. the name comes from the other player, so never trust it: no blanks, paths or dots */
  public function installFolder(mod:Dynamic):String
  @:privateAccess
  {
    for (raw in [mod.id, mod.title])
    {
      if (raw == null) continue;
      var parts = ("" + raw).split("\\").join("/").split("/");
      var last = "";
      for (part in parts) if (part != "") last = part;
      var n = safeName(last);
      var low = n.toLowerCase();
      var real = false;
      for (i in 0...n.length) if (n.charAt(i) != "." && n.charAt(i) != "_") real = true;
      // never install on top of this mod
      if (real && n.charAt(0) != "." && low != "fnfonline" && low != "fnfonlineadmin") return n;
    }
    return "downloaded-mod";
  }

  /** a file inside the zip must stay inside the mod folder */
  public function safeRelPath(rel:String):Bool
  @:privateAccess
  {
    if (rel.charAt(0) == "/" || rel.indexOf(":") >= 0 || rel.indexOf("\\") >= 0) return false;
    for (part in rel.split("/")) if (part == "..") return false;
    return true;
  }

  /** every file in a folder (just the paths, nothing is read yet) */
  public function listModFiles(dir:String, rel:String, out:Array<Dynamic>):Void
  @:privateAccess
  {
    for (name in FileUtil.readDir(dir))
    {
      if (name == ".git" || name == ".DS_Store" || name == "Thumbs.db") continue;
      var full = dir + "/" + name;
      var r = rel == "" ? name : rel + "/" + name;
      if (FileUtil.directoryExists(full)) listModFiles(full, r, out);
      else out.push({full: full, rel: r});
    }
  }

  /** picker side: send my copy of the mod to the server */
  public function sendMyMod():Void
  @:privateAccess
  {
    if (C.pick == null || C.pick.mod == null) return;
    var mod = C.pick.mod;
    waitStatus("getting ur mod ready for " + C.match.opponent + "...");
    M_Network.relay({type: "sending", pct: 0, zipping: true});
    M_Network.later(0.3, function(t:Dynamic) {
      C.upFiles = [];
      try
      {
        var src = mod.path != null ? "" + mod.path : "mods/" + mod.id;
        if (!FileUtil.directoryExists(src)) src = "mods/" + mod.id;
        listModFiles(src, modFolderName(mod), C.upFiles); // one folder inside the zip, phones unzip it straight into mods
      }
      catch (e:Dynamic)
      {
        C.upFiles = [];
      }
      if (C.upFiles.length == 0)
      {
        M_Network.relay({type: "mod_send_fail"});
        waitStatus("couldnt read ur mod, " + C.match.opponent + " will try GameBanana");
        return;
      }
      C.upKey = safeName(mod.id) + "_" + safeName("" + mod.version) + "_" + C.upFiles.length + "f";
      // same mod already on the server from an earlier match? skip the upload
      getJson(M_Network.serverUrl("/modstatus?job=up-" + C.upKey), function(st:Dynamic) {
        if (st.state == "ready" && st.size > 0)
        {
          M_Network.relay({type: "mod_ready", job: C.upKey, size: st.size});
          waitStatus("sent the mod to " + C.match.opponent + "!\nwaiting for them to install it...");
        }
        else upStart();
      }, function() {
        upStart();
      });
    });
  }

  public function upFail(why:String):Void
  @:privateAccess
  {
    M_Network.relay({type: "mod_send_fail"});
    waitStatus("couldnt send the mod (" + why + ")\n" + C.match.opponent + " will try GameBanana");
    C.upBytes = null;
  }

  public function upPost(body:Dynamic, onOk:Dynamic->Void):Void
  @:privateAccess
  {
    if (!C.matchActive) return;
    M_Network.postJson(M_Network.serverUrl("/modup"), body, function(res:Dynamic) {
      if (res.ok != true)
      {
        upFail("" + res.error);
        return;
      }
      C.upTries = 0;
      onOk(res);
    }, function() {
      // hiccup: try the same thing again a couple times
      (C.upTries = C.upTries + 1);
      if (C.upTries <= 3) M_Network.later(1, function(t:Dynamic) upPost(body, onOk));
      else upFail("connection");
    }, 60000);
  }

  public function upStart():Void
  @:privateAccess
  {
    C.upFile = 0;
    C.upPart = 0;
    C.upBytes = null;
    C.upTries = 0;
    upPost({id: C.upKey, op: "start"}, function(res:Dynamic) upNext());
  }

  public function upProgress():Void
  @:privateAccess
  {
    var pct = Std.int(C.upFile / C.upFiles.length * 100);
    waitStatus("sending ur mod to " + C.match.opponent + "...\n" + pct + "%");
    M_Network.relay({type: "sending", pct: pct});
  }

  /** sends the next bit: a bunch of small files, or the next piece of a big one */
  public function upNext():Void
  @:privateAccess
  {
    if (!C.matchActive) return;
    if (C.upFile >= C.upFiles.length)
    {
      upFinish();
      return;
    }
    var f = C.upFiles[C.upFile];
    if (C.upBytes == null)
    {
      try
      {
        C.upBytes = FileUtil.readBytesFromPath(f.full);
      }
      catch (e:Dynamic)
      {
        // cant read this one, skip it
        (C.upFile = C.upFile + 1);
        upNext();
        return;
      }
      C.upPart = 0;
    }
    if (C.upBytes.length > C.SEND_CHUNK)
    {
      // big file: piece by piece
      var n = Std.int(Math.ceil(C.upBytes.length / C.SEND_CHUNK));
      var start = C.upPart * C.SEND_CHUNK;
      var len = C.upBytes.length - start;
      if (len > C.SEND_CHUNK) len = C.SEND_CHUNK;
      var piece = Base64.encode(C.upBytes.sub(start, len));
      upPost({id: C.upKey, op: "part", path: f.rel, i: C.upPart, n: n, data: piece}, function(res:Dynamic) {
        C.upPart = C.upPart + 1;
        if (C.upPart >= n)
        {
          C.upBytes = null;
          C.upFile = C.upFile + 1;
          upProgress();
        }
        M_Network.later(0.02, function(t:Dynamic) upNext());
      });
      return;
    }
    // small files: pack as many as fit in one request
    var batch:Array<Dynamic> = [];
    var size:Int = 0;
    while (C.upFile < C.upFiles.length)
    {
      var g = C.upFiles[C.upFile];
      var b:Dynamic = C.upBytes;
      if (b == null)
      {
        try
        {
          b = FileUtil.readBytesFromPath(g.full);
        }
        catch (e:Dynamic)
        {
          b = null;
        }
        if (b == null)
        {
          C.upFile = C.upFile + 1;
          continue;
        }
      }
      if (b.length > C.SEND_CHUNK)
      {
        // a big one comes next, send what we have first
        (C.upBytes = b);
        C.upPart = 0;
        break;
      }
      if (batch.length > 0 && size + b.length > C.SEND_CHUNK) break;
      batch.push({path: g.rel, data: Base64.encode(b)});
      size += b.length;
      C.upBytes = null;
      C.upFile = C.upFile + 1;
      if (batch.length >= 300) break;
    }
    if (batch.length == 0)
    {
      upNext();
      return;
    }
    upPost({id: C.upKey, op: "batch", files: batch}, function(res:Dynamic) {
      upProgress();
      M_Network.later(0.02, function(t:Dynamic) upNext());
    });
  }

  /** everything is up: the server zips it, then the other player can download it */
  public function upFinish():Void
  @:privateAccess
  {
    waitStatus("sending ur mod to " + C.match.opponent + "...\nalmost done");
    upPost({id: C.upKey, op: "finish"}, function(res:Dynamic) upWaitReady(0));
  }

  public function upWaitReady(tries:Int):Void
  @:privateAccess
  {
    M_Network.later(1.5, function(t:Dynamic) {
      if (!C.matchActive) return;
      getJson(M_Network.serverUrl("/modstatus?job=up-" + C.upKey), function(st:Dynamic) {
        if (st.state == "ready")
        {
          M_Network.relay({type: "mod_ready", job: C.upKey, size: st.size});
          waitStatus("sent the mod to " + C.match.opponent + "!\nwaiting for them to install it...");
        }
        else if (st.state == "error") upFail("" + st.msg);
        else if (tries < 200) upWaitReady(tries + 1);
        else upFail("the server took too long");
      }, function() {
        if (tries < 200) upWaitReady(tries + 1);
        else upFail("connection");
      });
    });
  }

  /** makes a folder in mods. OpenFLs own file tools first (they work on phones too), the games FileUtil as backup */
  // (the openfl.filesystem way from ModHub is gone: on some Android phones just loading it broke the
  // keyboard check when the main menu opens = crash on start. back to the games own file tools)
  public function modMkdir(dir:String):Void
  @:privateAccess
  {
    FileUtil.createDirIfNotExists(dir);
  }

  public function modWrite(path:String, data:Dynamic):Void
  @:privateAccess
  {
    var slash = path.lastIndexOf("/");
    if (slash > 0) modMkdir(path.substr(0, slash));
    FileUtil.writeBytesToPath(path, data);
  }

  public function canWriteMods():Bool
  @:privateAccess
  {
    if (C.writeOk >= 0) return C.writeOk == 1;
    C.writeOk = 0;
    try
    {
      modWrite("mods/FNFOnline/installtest.txt", Base64.decode("b2s="));
      C.writeOk = 1;
    }
    catch (e:Dynamic)
    {
      trace("FNFOnline: cant save files here: " + e);
    }
    return C.writeOk == 1;
  }

  public function clearManual():Void
  @:privateAccess
  {
    for (p in C.manualParts)
    {
      try
      {
        if (C.onlineState != null) C.onlineState.remove(p, true);
        p.destroy();
      }
      catch (e:Dynamic) {}
    }
    C.manualParts = [];
    if (C.waitLabel != null) C.waitLabel.y = FlxG.height / 2 - 60;
  }

  /** couldnt install: show the link + buttons, the match keeps going and they pick another song */
  public function installFail(msg:String):Void
  @:privateAccess
  {
    C.installing = false;
    C.waitingForPicker = false;
    var modTitle = (C.pick != null && C.pick.mod != null) ? "" + C.pick.mod.title : (C.pick != null ? "" + C.pick.song : "that mod");
    M_Network.relay({type: "pick_missing", name: modTitle, reason: "install"});
    C.pick = null;
    if (C.screenName == "wait" && C.onlineState != null) startPickTimer(C.PICK_TIME + 5);
    msg += "\n" + C.match.opponent + " is picking another song";
    var link = C.modPage;
    if (link == null || link.length == 0)
    {
      // no page found: link a GameBanana search for it instead
      link = "https://gamebanana.com/search?_sSearchString=" + urlEncode(modTitle) + "&_idGameRow=8694";
    }
    C.modPage = link;
    waitStatus(msg + "\n\ninstall it by hand from:\n" + link);
    if (C.waitLabel != null) C.waitLabel.y = FlxG.height * 0.2;
    if (C.onlineState == null || C.screenName != "wait") return;

    clearManual();
    if (C.waitLabel != null) C.waitLabel.y = FlxG.height * 0.2;
    C.copyBtn = M_Screens.bigText(0, FlxG.height * 0.66, "COPY LINK");
    C.openBtn = M_Screens.bigText(0, FlxG.height * 0.66, "OPEN PAGE");
    C.copyBtn.x = FlxG.width * 0.28 - C.copyBtn.width / 2;
    C.openBtn.x = FlxG.width * 0.72 - C.openBtn.width / 2;
    C.manualLeaveBtn = M_Screens.bigText(0, FlxG.height * 0.82, "LEAVE");
    C.manualLeaveBtn.screenCenter(FlxAxes.X);
    C.manualParts = [C.copyBtn, C.openBtn, C.manualLeaveBtn];
    for (p in C.manualParts) C.onlineState.add(p);
  }

  public function updateManual():Void
  @:privateAccess
  {
    if (C.manualParts.length == 0) return;
    if (updateShortcutButtons()) return;
    if (M_Screens.clicked(C.copyBtn) || FlxG.keys.anyJustPressed([67])) // C
    {
      try
      {
        ClipboardUtil.setClipboard(C.modPage);
        waitStatus("link copied!\n\n" + C.modPage + "\n\npaste it in ur browser, install the mod, then play again");
      }
      catch (e:Dynamic)
      {
        waitStatus("couldnt copy, here's the link:\n" + C.modPage);
      }
      M_Screens.uiSound("confirmMenu", 1.0);
    }
    else if (M_Screens.clicked(C.openBtn) || FlxG.keys.anyJustPressed([79])) // O
    {
      M_Screens.uiSound("confirmMenu", 1.0);
      try
      {
        FlxG.openURL(C.modPage);
      }
      catch (e:Dynamic) {}
    }
    else if (M_Screens.clicked(C.manualLeaveBtn))
    {
      M_Screens.uiSound("cancelMenu", 1.0);
      C.manualParts = [];
      M_Stickers.leaveMatch();
      M_Network.goScreen("menu");
    }
  }

  /** url encoding without StringTools (mod scripts cant use it) */
  public function urlEncode(text:String):String
  @:privateAccess
  {
    var hex = "0123456789ABCDEF";
    var out = "";
    for (i in 0...text.length)
    {
      var c = text.charCodeAt(i);
      var ok = (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 45 || c == 46 || c == 95 || c == 126;
      if (ok) out += text.charAt(i);
      else if (c > 127) out += "%20"; // weird characters, search works fine without them
      else out += "%" + hex.charAt(c >> 4) + hex.charAt(c & 15);
    }
    return out;
  }

  public function getJson(url:String, onDone:Dynamic->Void, onFail:Void->Void):Void
  @:privateAccess
  {
    var loader = new URLLoader();
    loader.addEventListener("complete", function(e:Dynamic) {
      var res:Dynamic = null;
      try
      {
        res = Json.parse(loader.data);
      }
      catch (err:Dynamic) {}
      if (res == null) onFail();
      else onDone(res);
    });
    loader.addEventListener("ioError", function(e:Dynamic) {
      onFail();
    });
    loader.addEventListener("securityError", function(e:Dynamic) {
      onFail();
    });
    try
    {
      loader.load(new URLRequest(url));
    }
    catch (e:Dynamic)
    {
      onFail();
    }
  }

  public function startInstall(mod:Dynamic):Void
  @:privateAccess
  {
    C.installing = true;
    C.modPage = mod.gbId != null ? "https://gamebanana.com/mods/" + mod.gbId : "";
    C.manualParts = [];
    waitStatus("looking for " + mod.title + " on GameBanana...");
    if (mod.gbId != null)
    {
      getModFiles(mod, mod.gbId);
      return;
    }
    var url = "https://gamebanana.com/apiv11/Util/Search/Results?_sModelName=Mod&_sOrder=best_match&_idGameRow=8694&_sSearchString=" + urlEncode(mod.title);
    getJson(url, function(res:Dynamic) {
      var records:Array<Dynamic> = res._aRecords;
      if (records == null || records.length == 0)
      {
        installFail("couldnt find " + mod.title + " on GameBanana");
        return;
      }
      // only take a mod with the SAME name, a "close" match is usually a different mod
      var want = simpleName("" + mod.title);
      var best:Dynamic = null;
      for (r in records)
      {
        if (simpleName("" + r._sName) == want)
        {
          best = r;
          break;
        }
      }
      if (best == null)
      {
        installFail("couldnt find " + mod.title + " on GameBanana\n(" + C.match.opponent + "s game couldnt send it either)");
        return;
      }
      getModFiles(mod, best._idRow);
    }, function() {
      installFail("couldnt reach GameBanana");
    });
  }

  /** lowercase letters + numbers only, so "Vs. Drums!" == "vs drums" */
  public function simpleName(t:String):String
  @:privateAccess
  {
    var out = "";
    var low = t.toLowerCase();
    for (i in 0...low.length)
    {
      var c = low.charCodeAt(i);
      if ((c >= 48 && c <= 57) || (c >= 97 && c <= 122)) out += low.charAt(i);
    }
    return out;
  }

  public function getModFiles(mod:Dynamic, gbId:Dynamic):Void
  @:privateAccess
  {
    getJson("https://gamebanana.com/apiv11/Mod/" + gbId + "?_csvProperties=_sName,_aFiles,_sProfileUrl", function(res:Dynamic) {
      var files:Array<Dynamic> = res._aFiles;
      C.modPage = res._sProfileUrl;
      C.gbName = res._sName != null ? "" + res._sName : "" + mod.title;
      if (files == null || files.length == 0)
      {
        installFail("that mod has no files on GameBanana");
        return;
      }
      // the first file is usually the full mod (zip, rar or 7z, the server handles all of them)
      var file = files[0];
      serverPrep(mod, file);
    }, function() {
      installFail("couldnt reach GameBanana");
    });
  }

  /** our server downloads it, unpacks it (zip/rar/7z) and hands back a clean zip with just the mod */
  public function serverPrep(mod:Dynamic, file:Dynamic):Void
  @:privateAccess
  {
    waitStatus("getting " + mod.title + " ready...");
    M_Network.postJson(M_Network.serverUrl("/modprep"), {url: file._sDownloadUrl, name: modFolderName(mod)}, function(res:Dynamic) {
      if (!C.installing) return;
      if (res.ok != true)
      {
        directFallback(mod, file, res.error);
        return;
      }
      pollPrep(mod, file, res.job);
    }, function() {
      directFallback(mod, file, "the server couldnt prepare the mod");
    }, 80000);
  }

  public function pollPrep(mod:Dynamic, file:Dynamic, job:String):Void
  @:privateAccess
  {
    M_Network.later(1.5, function(t:Dynamic) {
      if (!C.installing) return;
      getJson(M_Network.serverUrl("/modstatus?job=" + job), function(st:Dynamic) {
        if (!C.installing) return;
        var mb = Std.int(file._nFilesize / 1048576);
        if (st.state == "ready")
        {
          downloadZip(mod, M_Network.serverUrl("/modfile?job=" + job), st.size, function(why:Dynamic) {
            directFallback(mod, file, why);
          });
          return;
        }
        if (st.state == "error")
        {
          // not a V-Slice mod = no point trying anything else
          if (("" + st.msg).indexOf("V-Slice") >= 0) installFail("the GameBanana download of " + C.gbName + "\nisnt the V-Slice version (its probably for an old FNF)");
          else directFallback(mod, file, st.msg);
          return;
        }
        var what = st.state == "downloading" ? "server is downloading " + mod.title + " (" + mb + " MB)" : (st.state == "unpacking" ? "server is unpacking " + mod.title : (st.state == "packing" ? "server is packing " + mod.title : "server is starting..."));
        waitStatus(what + (st.state == "downloading" ? "\n" + st.pct + "%" : "\nhang on..."));
        if (st.state == "downloading" && st.pct >= C.lastPctSent + 10)
        {
          C.lastPctSent = st.pct;
          M_Network.relay({type: "installing", pct: Std.int(st.pct / 2)});
        }
        pollPrep(mod, file, job);
      }, function() {
        // one missed poll is fine, keep trying
        pollPrep(mod, file, job);
      });
    });
  }

  /** server route failed: if GameBanana has it as a plain .zip, grab it directly instead */
  public function directFallback(mod:Dynamic, file:Dynamic, why:String):Void
  @:privateAccess
  {
    if (!C.installing) return;
    var name = ("" + file._sFile).toLowerCase();
    if (name.length > 4 && name.substr(name.length - 4) == ".zip")
    {
      waitStatus("trying a direct download...");
      downloadZip(mod, file._sDownloadUrl, file._nFilesize, function(why2:Dynamic) {
        installFail("couldnt install " + mod.title + " (" + why2 + ")");
      });
      return;
    }
    installFail("couldnt install " + mod.title + (why != null ? " (" + why + ")" : ""));
  }

  public function downloadZip(mod:Dynamic, url:String, size:Dynamic, onFail:String->Void):Void
  @:privateAccess
  {
    if (FlxG.onMobile && !canWriteMods())
    {
      if (isIOS()) shortcutInstall(mod, url);
      else installFail("this phone cant install mods by itself (" + mod.title + ")\nthe game blocks saving files here");
      return;
    }
    var total:Float = (size != null && size > 0) ? size : 1;
    var mb = Std.int(total / 1048576);
    waitStatus("downloading " + mod.title + " (" + mb + " MB)...\n0%");
    var loader = new URLLoader();
    loader.dataFormat = "binary";
    C.lastPctSent = -1;
    loader.addEventListener("progress", function(e:Dynamic) {
      if (!C.installing) return;
      var t:Float = e.bytesTotal > 0 ? e.bytesTotal : total;
      var pct = Std.int(e.bytesLoaded / t * 100);
      waitStatus("downloading " + mod.title + " (" + mb + " MB)...\n" + pct + "%");
      if (pct >= C.lastPctSent + 10)
      {
        C.lastPctSent = pct;
        M_Network.relay({type: "installing", pct: 50 + Std.int(pct / 2)});
      }
    });
    loader.addEventListener("complete", function(e:Dynamic) {
      if (!C.installing) return;
      unpackMod(mod, loader.data, C.modPage);
    });
    loader.addEventListener("ioError", function(e:Dynamic) {
      if (C.installing) onFail("download failed");
    });
    try
    {
      var req = new URLRequest(url);
      try
      {
        req.idleTimeout = 120000;
      }
      catch (e2:Dynamic) {}
      loader.load(req);
    }
    catch (e:Dynamic)
    {
      onFail("download failed");
    }
  }

  public function unpackMod(mod:Dynamic, bytes:Dynamic, page:String):Void
  @:privateAccess
  {
    waitStatus("installing " + mod.title + "...");
    var entries:Array<Dynamic> = null;
    try
    {
      entries = FileUtil.readZIPFromBytes(bytes);
    }
    catch (e:Dynamic)
    {
      installFail("couldnt unzip the mod");
      return;
    }

    // find where the mod actually starts inside the zip (the folder with _polymod_meta.json)
    var prefix:Dynamic = null;
    for (en in entries)
    {
      var n:String = en.fileName;
      var at = n.lastIndexOf("_polymod_meta.json");
      if (at >= 0 && at + 18 == n.length)
      {
        var pre = n.substr(0, at);
        if (prefix == null || pre.length < prefix.length) prefix = pre;
      }
    }
    if (prefix == null)
    {
      installFail("that download isnt the V-Slice version of " + mod.title + "\n(its probably for an old FNF)");
      return;
    }

    // phone ports use .astc pictures, PC cant load those (crashes with "no IMAGE asset")
    if (!FlxG.onMobile)
    {
      var names:Array<String> = [];
      for (en in entries) names.push("" + en.fileName);
      var phoneOnly = 0;
      for (en in entries)
      {
        var n:String = en.fileName;
        if (n.length > 5 && n.substr(n.length - 5).toLowerCase() == ".astc" && names.indexOf(n.substr(0, n.length - 5) + ".png") < 0) phoneOnly++;
      }
      if (phoneOnly > 0)
      {
        installFail("thats the PHONE version of the mod (" + phoneOnly + " .astc pictures),\nPC cant load it. get the PC version from GameBanana");
        return;
      }
    }

    var root = "mods/" + installFolder(mod); // always its own folder, never loose in mods
    try
    {
      modMkdir(root);
      for (en in entries)
      {
        var n:String = en.fileName;
        if (n.indexOf(prefix) != 0) continue;
        var rel = n.substr(prefix.length);
        if (rel.length == 0 || rel.charAt(rel.length - 1) == "/") continue;
        if (!safeRelPath(rel)) continue;
        // make the folders first
        var parts = rel.split("/");
        var dir = root;
        for (k in 0...parts.length - 1)
        {
          dir += "/" + parts[k];
          modMkdir(dir);
        }
        modWrite(root + "/" + rel, en.data);
      }
    }
    catch (e:Dynamic)
    {
      installFail("couldnt save the mod files: " + e);
      return;
    }

    waitStatus("installed! loading the mod...");
    // remember the match, reloading mods restarts this script too
    M_Network.getName();
    C.save.data.carry = {sid: C.sid, match: C.match, pick: C.pick};
    C.save.flush();
    C.netGen = C.netGen + 1; // stop old requests from doing anything
    (C.installing = false);
    try
    {
      PolymodHandler.forceReloadAssets();
    }
    catch (e:Dynamic)
    {
      // reload failed, at least try to continue in this script
      C.save.data.carry = null;
      C.save.flush();
      finishInstall();
    }
  }

  /** Shortcuts only exist on iPhone/iPad */
  public function isIOS():Bool
  @:privateAccess
  {
    var d = M_Chat.getDevice();
    if (d == "iphone") return true;
    if (d == "android" || d == "pc") return false;
    try
    {
      var cap:Dynamic = Type.resolveClass("openfl.system.Capabilities");
      if (cap != null)
      {
        var os = ("" + cap.os).toLowerCase();
        if (os.indexOf("android") >= 0) return false;
        if (os.indexOf("ios") >= 0 || os.indexOf("iphone") >= 0 || os.indexOf("ipad") >= 0) return true;
      }
    }
    catch (e:Dynamic) {}
    return FlxG.onMobile; // couldnt tell, try the Shortcut anyway
  }

  public function shortcutInstall(mod:Dynamic, url:String):Void
  @:privateAccess
  {
    C.shortcutPending = {mod: mod, url: url};
    C.installing = true;
    M_Network.relay({type: "installing", pct: 50});
    showShortcutButtons();
    runShortcut();
  }

  public function runShortcut():Void
  @:privateAccess
  {
    if (C.shortcutPending == null) return;
    try
    {
      // the game only opens http(s) links (it puts http:// in front of anything else),
      // so open a server page that sends Safari on to the Shortcut
      var u = "" + C.shortcutPending.url;
      var at = u.indexOf("job=");
      var job = at >= 0 ? u.substr(at + 4) : "";
      FlxG.openURL(M_Network.serverUrl("/sc?job=" + job));
    }
    catch (e:Dynamic) {}
  }

  public function showShortcutButtons():Void
  @:privateAccess
  {
    if (C.onlineState == null || C.screenName != "wait" || C.shortcutPending == null) return;
    clearManual();
    var title = C.shortcutPending.mod != null ? "" + C.shortcutPending.mod.title : "the mod";
    if (C.waitText0.indexOf("cant find") < 0)
      waitStatus("installing " + title + " with the Shortcut...\nwhen it says its done, come back and tap DONE\n(no Shortcut yet? tap GET SHORTCUT first)");
    if (C.waitLabel != null) C.waitLabel.y = FlxG.height * 0.16;
    C.scInstallBtn = M_Screens.bigText(0, FlxG.height * 0.55, "INSTALL");
    C.scDoneBtn = M_Screens.bigText(0, FlxG.height * 0.55, "DONE");
    C.scInstallBtn.x = FlxG.width * 0.3 - C.scInstallBtn.width / 2;
    C.scDoneBtn.x = FlxG.width * 0.7 - C.scDoneBtn.width / 2;
    C.scGetBtn = M_Screens.bigText(0, FlxG.height * 0.75, "GET SHORTCUT");
    C.scSkipBtn = M_Screens.bigText(0, FlxG.height * 0.75, "SKIP");
    C.scGetBtn.x = FlxG.width * 0.36 - C.scGetBtn.width / 2;
    C.scSkipBtn.x = FlxG.width * 0.8 - C.scSkipBtn.width / 2;
    C.scDoneBtn.color = 0xFF7CFF7C;
    C.manualParts = [C.scInstallBtn, C.scDoneBtn, C.scGetBtn, C.scSkipBtn];
    for (p in C.manualParts) C.onlineState.add(p);
  }

  /** runs from updateManual while the Shortcut buttons are up */
  public function updateShortcutButtons():Bool
  @:privateAccess
  {
    if (C.shortcutPending == null || C.scDoneBtn == null || C.manualParts.indexOf(C.scDoneBtn) < 0) return false;
    if (M_Screens.clicked(C.scInstallBtn))
    {
      M_Screens.uiSound("confirmMenu", 1.0);
      runShortcut();
    }
    else if (M_Screens.clicked(C.scGetBtn))
    {
      M_Screens.uiSound("confirmMenu", 1.0);
      try
      {
        FlxG.openURL(C.SHORTCUT_LINK != "" ? C.SHORTCUT_LINK : C.DISCORD_URL);
      }
      catch (e:Dynamic) {}
    }
    else if (M_Screens.clicked(C.scDoneBtn))
    {
      M_Screens.uiSound("confirmMenu", 1.0);
      waitStatus("loading the mod...");
      // reload all mods (restarts this script too), then check the song is there
      M_Network.getName();
      C.save.data.carry = {sid: C.sid, match: C.match, pick: C.pick, shortcut: C.shortcutPending};
      C.save.flush();
      C.netGen = C.netGen + 1;
      C.installing = false;
      try
      {
        PolymodHandler.forceReloadAssets();
      }
      catch (e:Dynamic)
      {
        C.save.data.carry = null;
        C.save.flush();
        finishInstall();
      }
    }
    else if (M_Screens.clicked(C.scSkipBtn))
    {
      M_Screens.uiSound("cancelMenu", 1.0);
      C.shortcutPending = null;
      clearManual();
      installFail("skipped installing");
    }
    return true;
  }

  /** after the mod reload: check the song is there now and start */
  public function finishInstall():Void
  @:privateAccess
  {
    if (findSong(C.pick) != null)
    {
      C.shortcutPending = null;
      M_Network.relay({type: "pick_ok"});
      M_Screens3.startSong();
    }
    else if (C.shortcutPending != null)
    {
      // the Shortcut didnt put it there (yet): back to the install screen
      (C.waitText0 = "cant find " + (C.pick != null && C.pick.mod != null ? C.pick.mod.title : "the mod") + " yet.\ndid the Shortcut say it finished? try again");
      C.installing = true;
      M_Network.goScreen("wait");
    }
    else
    {
      M_Network.relay({type: "pick_no"});
      M_Stickers.leaveMatch();
      M_Network.goScreen("menu");
    }
  }
}
