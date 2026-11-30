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

// PROFILE SCREEN, BOTPLAY CHECK, MODIFIERS, BACKGROUND COLORS, ADMIN INFO
//
// buildProfile() = the profile screen
// scanBotplay() = looks for botplay scripts in other mods and turns them off
// addRuleToggles() / applyRules() = room modifiers
// applyBg() / nextBg() = online menu background colors
// openInfo() = the info card in the admin panel
//
// sections in here: profile, botplay, modifiers, colors

class FNFOnlineColors
{
  public function new() {}

  // links to the main file (C = all the shared variables) and the other parts
  public var C:FNFOnline = null;
  public var M_Chat:FNFOnlineChat = null;
  public var M_Network:FNFOnlineNetwork = null;
  public var M_Owner:FNFOnlineOwner = null;
  public var M_Profile:FNFOnlineProfile = null;
  public var M_Screens:FNFOnlineScreens = null;
  public var M_Screens2:FNFOnlineScreens2 = null;
  public var M_Screens3:FNFOnlineScreens3 = null;
  public var M_Songs:FNFOnlineSongs = null;

  /** the main file calls this when the mod loads */
  public function linkUp():Void
  @:privateAccess
  {
    C = FNFOnline.instance;
    M_Chat = C.M_Chat;
    M_Network = C.M_Network;
    M_Owner = C.M_Owner;
    M_Profile = C.M_Profile;
    M_Screens = C.M_Screens;
    M_Screens2 = C.M_Screens2;
    M_Screens3 = C.M_Screens3;
    M_Songs = C.M_Songs;
  }


  /** the picture panel on the online menu (top left corner, same as the concept):
   *  a dark panel with a black framed window and the profile picture inside it */
  public function addMenuFrame():Void
  @:privateAccess
  {
    C.frameName = null;
    var logged = M_Network.isLoggedIn();
    var bez = new FlxSprite(0, 0);
    bez.loadGraphic(Paths.image("online/home/profilebox"));
    bez.antialiasing = true;
    C.onlineState.add(bez);

    var wx:Float = 13;
    var wy:Float = 7;
    var ws:Int = 134;
    var bw:Int = 7;
    var inner:Int = ws - bw * 2;
    var pic = new FlxSprite();
    var haveImg = false;
    if (logged)
    {
      haveImg = M_Profile.loadPfpInto(pic, M_Profile.myPfp());
    }
    if (!haveImg) pic.makeGraphic(64, 64, 0xFF4F6B73);
    pic.antialiasing = true;
    pic.setGraphicSize(inner, inner);
    pic.updateHitbox();
    pic.x = wx + bw;
    pic.y = wy + bw;
    C.onlineState.add(pic);

    var win = new FlxSprite(wx, wy);
    win.makeGraphic(ws, ws, 0x00000000, true);
    FlxSpriteUtil.drawRoundRect(win, bw / 2, bw / 2, ws - bw, ws - bw, 18, 18, 0x00000000, {thickness: bw, color: 0xFF000000});
    win.antialiasing = true;
    C.onlineState.add(win);

    C.frameSpr = bez;
    C.homeFrameParts = [bez, pic, win];
    if (!logged)
    {
      // logged out: empty window + "LOG IN"
      (C.frameName = new FlxText(wx, wy + ws / 2 - 18, ws, "LOG IN", 30));
      C.frameName.setFormat(M_Screens.digitFont(), 30, 0xFFFFFFFF, "center", FlxTextBorderStyle.OUTLINE, 0xFF000000);
      C.frameName.borderSize = 2;
      C.onlineState.add(C.frameName);
      C.homeFrameParts.push(C.frameName);
    }
  }

  public function setPfp(p:String):Void
  @:privateAccess
  {
    M_Network.getName();
    C.save.data.pfp = p;
    C.save.flush();
    if (p == "custom") M_Profile.uploadCustomPfp();
    else
    {
      C.pfpUploadedAs = "";
      if (C.connected) M_Network.send({t: "profile_set", pfp: p});
    }
  }

  public function buildProfile():Void
  @:privateAccess
  {
    C.loginOpen = false;
    C.loginParts = [];
    C.profBtns = [];
    C.profSel = 0;
    var title = M_Screens.bigText(0, 14, "PROFILE");
    title.screenCenter(FlxAxes.X);
    C.onlineState.add(title);

    // the screens are laid out for a 1280 wide game; on wider phones the monitor camera centers the whole width,
    // so everything moves over by the extra width / 2 (the home screen does the same with layoutShift)
    var PX:Float = M_Screens.layoutShift();
    C.profPendingPfp = null;
    C.bgPreview = -1;
    // left column, top to bottom: frame (y 118..378), arrows (384..496), tip, CUSTOM PICTURE + SAVE side by side (528..578)
    var parts = M_Profile.putFrame(110 + PX, 118, 260, M_Profile.myPfp());
    if (parts != null)
    {
      C.profFrame = parts[0];
      C.profIcon = parts[1];
    }
    C.profPrev = M_Screens.makeArrow("left", 0.75);
    C.profPrev.x = 160 + PX - C.profPrev.width / 2;
    C.profPrev.y = 384;
    C.profNext = M_Screens.makeArrow("right", 0.75);
    C.profNext.x = 320 + PX - C.profNext.width / 2;
    C.profNext.y = 384;
    C.onlineState.add(C.profPrev);
    C.onlineState.add(C.profNext);
    C.profCustomBox = M_Screens.styledBox(196, 50, C.COL_PURPLE, 4);
    C.profCustomBox.x = 80 + PX;
    C.profCustomBox.y = 528;
    C.onlineState.add(C.profCustomBox);
    C.profCustomBtn = new FlxText(80 + PX, 540, 196, "CUSTOM PICTURE", 22);
    C.profCustomBtn.setFormat(M_Screens.digitFont(), 22, 0xFFFFFFFF, "center", FlxTextBorderStyle.OUTLINE, 0xFF000000);
    C.profCustomBtn.borderSize = 2;
    C.onlineState.add(C.profCustomBtn);
    C.profSaveBox = M_Screens.styledBox(116, 50, C.COL_GREEN, 4);
    C.profSaveBox.x = 284 + PX;
    C.profSaveBox.y = 528;
    C.onlineState.add(C.profSaveBox);
    C.profSaveBtn = new FlxText(284 + PX, 540, 116, "SAVED", 22);
    C.profSaveBtn.setFormat(M_Screens.digitFont(), 22, 0xFFFFFFFF, "center", FlxTextBorderStyle.OUTLINE, 0xFF000000);
    C.profSaveBtn.borderSize = 2;
    C.onlineState.add(C.profSaveBtn);
    var tip = new FlxText(80 + PX, 500, 320, "tap the arrows to change ur picture", 18);
    tip.setFormat(M_Screens.digitFont(), 18, 0xFFAAAAAA, "center", FlxTextBorderStyle.OUTLINE, 0xFF000000);
    tip.borderSize = 2;
    C.onlineState.add(tip);

    C.profName = new FlxText(470 + PX, 125, 0, M_Network.getName(), 54);
    C.profName.setFormat(M_Screens.bigFont(), 54, 0xFFFFFFFF, "left", FlxTextBorderStyle.OUTLINE, 0xFF000000);
    C.profName.borderSize = 3;
    C.onlineState.add(C.profName);
    C.profInfo = new FlxText(472 + PX, 190, 760, "loading...", 24);
    C.profInfo.setFormat(M_Screens.digitFont(), 24, 0xFFFFD84A, "left", FlxTextBorderStyle.OUTLINE, 0xFF000000);
    C.profInfo.borderSize = 2;
    C.onlineState.add(C.profInfo);

    var y:Float = 250;
    for (id in ["name", "pass", "bg", "device", "fr", "join", "logout"])
    {
      var box = M_Screens.styledBox(720, 44, 0xFFFFFFFF, 4); // white = tintable
      box.x = 462 + PX;
      box.y = y - 4;
      C.onlineState.add(box);
      var t = new FlxText(482 + PX, y + 2, 0, "", 28);
      t.setFormat(M_Screens.digitFont(), 28, 0xFFFFFFFF, "left", FlxTextBorderStyle.OUTLINE, 0xFF000000);
      t.borderSize = 2;
      C.onlineState.add(t);
      C.profBtns.push({t: t, id: id, box: box});
      y += 50;
    }
    C.profStatus = M_Screens.makeText(FlxG.height - 60, "", 24);
    C.onlineState.add(C.profStatus);
    M_Screens.addBackButton();
    refreshProfile();
    M_Profile.refreshSaveBtn();
    if (C.connected) M_Network.send({t: "profile_get"});
    else M_Network.connect();
  }

  public function refreshProfile():Void
  @:privateAccess
  {
    if (C.profBtns.length == 0) return;
    var p = C.acctProfile;
    if (C.profName != null) C.profName.text = M_Network.getName();
    if (C.profInfo != null && p != null) C.profInfo.text = M_Chat.profileLine(p.p) + M_Chat.badgeTag(p.p);
    for (i in 0...C.profBtns.length)
    {
      var b = C.profBtns[i];
      var label = "";
      if (b.id == "name")
      {
        var left:Float = p != null && p.nameLeft != null ? p.nameLeft : 0;
        label = left > 0 ? "CHANGE NAME (again in " + Math.ceil(left / 86400000) + " days)" : "CHANGE NAME";
      }
      else if (b.id == "pass") label = "CHANGE PASSWORD";
      else if (b.id == "bg") label = "BACKGROUND: " + C.BG_NAMES[bgIndex()];
      else if (b.id == "device") label = "DEVICE: " + (M_Chat.getDevice() == "" ? "?" : M_Chat.getDevice().toUpperCase());
      else if (b.id == "fr") label = "FRIEND REQUESTS: " + (p != null && p.noFR == true ? "OFF" : "ON");
      else if (b.id == "join") label = "FRIENDS CAN JOIN MY ROOM: " + (p != null && p.noJoin == true ? "OFF" : "ON");
      else if (b.id == "logout") label = "LOG OUT";
      b.t.text = label;
      b.t.color = 0xFFFFFFFF;
      if (b.box != null) b.box.color = b.id == "logout" ? (i == C.profSel ? 0xFFFF5A50 : C.COL_RED) : (i == C.profSel ? C.COL_BLUE : C.COL_NAVY);
    }
  }

  public function gotProfile(msg:Dynamic):Void
  @:privateAccess
  {
    var keepLeft = C.acctProfile != null ? C.acctProfile.nameLeft : 0;
    C.acctProfile = msg;
    if (msg.nameLeft != null && msg.nameLeft < 0) C.acctProfile.nameLeft = keepLeft; // -1 = didnt say
    // the server remembers ur picture (other devices too)
    try
    {
      if (msg.p != null && msg.p.pfp != null && C.PFP_LIST.indexOf("" + msg.p.pfp) >= 0)
      {
        M_Network.getName();
        if (C.save.data.pfp != msg.p.pfp && C.save.data.pfp != "custom")
        {
          C.save.data.pfp = "" + msg.p.pfp;
          C.save.flush();
          if (C.screenName == "profile") swapProfileIcon();
        }
      }
    }
    catch (e:Dynamic) {}
    refreshProfile();
  }

  public function swapProfileIcon():Void
  @:privateAccess
  {
    if (C.profFrame == null) return;
    if (C.profIcon != null)
    {
      C.onlineState.remove(C.profIcon, true);
      C.profIcon.destroy();
    }
    C.profIcon = M_Profile.makePfp(M_Profile.shownPfp(), C.profFrame.x, C.profFrame.y, C.profFrame.width);
    C.onlineState.insert(C.onlineState.members.indexOf(C.profFrame), C.profIcon);
  }

  public function profileAction(id:String):Void
  @:privateAccess
  {
    if (id == "name")
    {
      if (C.acctProfile != null && C.acctProfile.nameLeft != null && C.acctProfile.nameLeft > 0)
      {
        M_Screens.uiSound("cancelMenu", 1.0);
        C.profStatus.text = "u can only change ur name once a month";
        return;
      }
      M_Screens2.openPopup("myname", false);
    }
    else if (id == "pass") M_Screens2.openPopup("oldpass", false);
    else if (id == "bg")
    {
      // try the next color (SAVE keeps it)
      (C.bgPreview = (bgIndex() + 1) % C.BG_NAMES.length);
      M_Screens.uiSound("scrollMenu", 1.0);
      applyBg(C.bgSprite);
      refreshProfile();
      M_Profile.refreshSaveBtn();
      if (C.profStatus != null && M_Profile.profileUnsaved()) C.profStatus.text = "press SAVE to keep it";
    }
    else if (id == "device")
    {
      M_Screens.uiSound("scrollMenu", 1.0);
      M_Chat.showDevicePrompt(0);
    }
    else if (id == "fr")
    {
      var off = !(C.acctProfile != null && C.acctProfile.noFR == true);
      if (C.acctProfile != null) C.acctProfile.noFR = off;
      if (C.connected) M_Network.send({t: "profile_set", noFR: off});
      M_Screens.uiSound("scrollMenu", 1.0);
      C.profStatus.text = off ? "nobody can send u friend requests now" : "friend requests are on";
      refreshProfile();
    }
    else if (id == "join")
    {
      var off = !(C.acctProfile != null && C.acctProfile.noJoin == true);
      if (C.acctProfile != null) C.acctProfile.noJoin = off;
      if (C.connected) M_Network.send({t: "profile_set", noJoin: off});
      M_Screens.uiSound("scrollMenu", 1.0);
      C.profStatus.text = off ? "friends need ur code to join now" : "friends can join ur room from FRIENDS";
      refreshProfile();
    }
    else if (id == "logout")
    {
      M_Screens.uiSound("cancelMenu", 1.0);
      M_Network.disconnect();
      M_Network.setToken("");
      C.acctProfile = null;
      C.noticeMsg = "logged out";
      M_Network.goScreen("menu");
    }
  }

  public function updateProfile(elapsed:Float):Void
  @:privateAccess
  {
    if (C.deviceOpen)
    {
      M_Chat.updateDevicePrompt();
      if (!C.deviceOpen) refreshProfile();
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
      M_Profile.dropProfileChanges();
      M_Network.goScreen("menu");
      return;
    }
    M_Screens.tickArrow(C.profPrev);
    M_Screens.tickArrow(C.profNext);
    if (C.pickingPfp) return;
    if (M_Screens.clicked(C.profCustomBtn) || M_Screens.clicked(C.profCustomBox) || FlxG.keys.anyJustPressed([67])) // c
    {
      M_Profile.pickCustomPfp();
      return;
    }
    if (M_Screens.clicked(C.profSaveBtn) || M_Screens.clicked(C.profSaveBox) || (FlxG.keys.pressed.CONTROL && FlxG.keys.anyJustPressed([83]))) // ctrl+s
    {
      M_Profile.saveProfileChanges();
      return;
    }
    var dir = 0;
    if (M_Screens.clicked(C.profPrev) || FlxG.keys.anyJustPressed([37, 65])) dir = -1; // left, a
    if (M_Screens.clicked(C.profNext) || FlxG.keys.anyJustPressed([39, 68])) dir = 1; // right, d
    if (dir != 0)
    {
      if (!TouchUtil.justReleased) M_Screens.arrowPress(dir < 0 ? C.profPrev : C.profNext); // keyboard: show a press
      var list = M_Profile.pfpCycle();
      var i = list.indexOf(M_Profile.shownPfp());
      C.profPendingPfp = list[(i + dir + list.length) % list.length];
      M_Screens.uiSound("scrollMenu", 1.0);
      swapProfileIcon();
      M_Profile.refreshSaveBtn();
      if (C.profStatus != null) C.profStatus.text = M_Profile.profileUnsaved() ? "press SAVE to keep it" : "";
      return;
    }
    if (FlxG.keys.anyJustPressed([38, 87])) // up, w
    {
      C.profSel = (C.profSel + C.profBtns.length - 1) % C.profBtns.length;
      M_Screens.uiSound("scrollMenu", 0.4);
      refreshProfile();
    }
    else if (FlxG.keys.anyJustPressed([40, 83])) // down, s
    {
      C.profSel = (C.profSel + 1) % C.profBtns.length;
      M_Screens.uiSound("scrollMenu", 0.4);
      refreshProfile();
    }
    else if (M_Screens.keyAccept()) profileAction(C.profBtns[C.profSel].id);
    else
    {
      for (i in 0...C.profBtns.length)
      {
        if (M_Screens.clicked(C.profBtns[i].t) || (C.profBtns[i].box != null && M_Screens.clicked(C.profBtns[i].box)))
        {
          C.profSel = i;
          refreshProfile();
          profileAction(C.profBtns[i].id);
          break;
        }
      }
    }
  }

  public function gotNameResult(msg:Dynamic):Void
  @:privateAccess
  {
    if (msg.ok == true)
    {
      M_Screens.uiSound("confirmMenu", 1.0);
      M_Network.setName("" + msg.name);
      C.myServerName = "" + msg.name;
      if (C.acctProfile != null) C.acctProfile.nameLeft = 30 * 86400000;
      // the server dropped the old session, come back with the new name
      M_Network.disconnect();
      M_Network.later(0.4, function(t:Dynamic) {
        M_Network.connect();
      });
    }
    else M_Screens.uiSound("cancelMenu", 1.0);
    if (C.profStatus != null && C.screenName == "profile") C.profStatus.text = "" + msg.msg;
    else if (C.onlineState != null && FlxG.state == C.onlineState) M_Chat.putToast("" + msg.msg);
    refreshProfile();
  }

  public function isScriptFile(n:String):Bool
  @:privateAccess
  {
    var l = n.toLowerCase();
    for (e in C.SCRIPT_EXTS) if (l.length > e.length && l.substr(l.length - e.length) == e) return true;
    return false;
  }

  public function scanBotplay():Void
  @:privateAccess
  {
    if (C.botplayScanned) return;
    C.botplayScanned = true;
    if (M_Songs.isIOS()) return;
    try
    {
      if (!FileUtil.directoryExists("mods")) return;
    }
    catch (e:Dynamic)
    {
      return;
    }
    var stack:Array<Dynamic> = [{p: "mods", d: 0, bot: false}];
    var seen = 0;
    var hits:Array<String> = [];
    while (stack.length > 0 && seen < 12000)
    {
      var cur = stack.pop();
      var names:Array<String> = [];
      try
      {
        names = FileUtil.readDir(cur.p);
      }
      catch (e:Dynamic) {}
      for (n in names)
      {
        seen++;
        var name = "" + n;
        if (cur.d == 0 && (name == "FNFOnline" || name == "FNFOnlineAdmin")) continue;
        var path = cur.p + "/" + name;
        var bot = cur.bot || name.toLowerCase().indexOf("botplay") >= 0;
        var isDir = false;
        try
        {
          isDir = FileUtil.directoryExists(path);
        }
        catch (e:Dynamic) {}
        if (isDir)
        {
          if (cur.d < 7) stack.push({p: path, d: cur.d + 1, bot: bot});
        }
        else if (bot && isScriptFile(name)) hits.push(path);
      }
    }
    for (h in hits)
    {
      if (disableScript(h)) C.botplayDisabled.push(h);
    }
    if (C.botplayDisabled.length > 0)
    {
      C.botplayNeedsRestart = true;
      trace("FNFOnline: turned off botplay scripts: " + C.botplayDisabled.join(", "));
    }
  }

  /** keeps a .off copy and empties the script so it does nothing */
  public function disableScript(path:String):Bool
  @:privateAccess
  {
    try
    {
      var bytes = FileUtil.readBytesFromPath(path);
      if (bytes == null) return false;
      var text = bytes.toString();
      if (text.indexOf("disabled by FNF Online") >= 0) return false; // done before
      var force:Dynamic = null;
      try
      {
        force = Type.createEnum(Type.resolveEnum("funkin.util.FileWriteMode"), "Force");
      }
      catch (e:Dynamic) {}
      if (force == null) return false; // cant overwrite files on this version
      FileUtil.writeBytesToPath(path + ".off", bytes, force);
      FileUtil.writeBytesToPath(path, Base64.decode("Ly8gZGlzYWJsZWQgYnkgRk5GIE9ubGluZTogYm90cGxheSBpc250IGFsbG93ZWQgb25saW5lLiB0aGUgb2xkIGZpbGUgaXMgbmV4dCB0byB0aGlzIG9uZSAoLm9mZikK"), force);
      return true;
    }
    catch (e:Dynamic)
    {
      trace("FNFOnline: couldnt turn off " + path + ": " + e);
    }
    return false;
  }

  /** shows the "botplay got turned off, restart" box. true = stop, cant play */
  public function botplayBlocks():Bool
  @:privateAccess
  {
    scanBotplay(); // runs once (the menu delays it so it cant hitch the intro animation)
    if (!C.botplayNeedsRestart) return false;
    M_Screens.uiSound("cancelMenu", 1.0);
    var list = C.botplayDisabled.slice(0, 3).join("\n");
    if (C.botplayDisabled.length > 3) list += "\n+" + (C.botplayDisabled.length - 3) + " more";
    M_Screens2.showNewsPopup("BOTPLAY ISNT ALLOWED ONLINE.\nwe turned it off:\n" + list + "\n\nRESTART THE GAME to play online", "botplay");
    return true;
  }

  /** in a match: botplay switched on some other way = turn it off + tell the owner */
  public function checkBotplayInSong(play:Dynamic):Void
  @:privateAccess
  {
    try
    {
      if (play.isBotPlayMode == true)
      {
        play.isBotPlayMode = false;
        if (!C.botFlagged)
        {
          C.botFlagged = true;
          M_Network.send({t: "cheat_flag", what: "botplay turned on during a match"});
        }
      }
    }
    catch (e:Dynamic) {}
  }

  public function addRuleToggles(y:Float):Void
  @:privateAccess
  {
    C.ruleTexts = [];
    var lbl = M_Screens.makeText(y, "MODIFIERS (tap to turn on):", 22);
    lbl.color = 0xFFAAAAAA;
    C.onlineState.add(lbl);
    y += 34;
    for (id in ["sudden", "fast", "sick"])
    {
      var t = new FlxText(0, y, 0, "", 26);
      t.setFormat(M_Screens.digitFont(), 26, 0xFFFFFFFF, "center", FlxTextBorderStyle.OUTLINE, 0xFF000000);
      t.borderSize = 2;
      C.onlineState.add(t);
      C.ruleTexts.push({t: t, id: id});
      y += 36;
    }
    refreshRules();
  }

  public function ruleOn(r:Dynamic, id:String):Bool
  @:privateAccess
  {
    if (r == null) return false;
    if (id == "sudden") return r.sudden == true;
    if (id == "fast") return r.fast == true;
    return r.sick == true;
  }

  public function ruleName(id:String):String
  @:privateAccess
  {
    if (id == "sudden") return "SUDDEN DEATH (1 miss = u lose)";
    if (id == "fast") return "FAST ARROWS (1.4x scroll speed)";
    return "SICK ONLY (anything but sick = u lose)";
  }

  public function refreshRules():Void
  @:privateAccess
  {
    for (r in C.ruleTexts)
    {
      var on = ruleOn(C.roomRules, r.id);
      r.t.text = (on ? "[X] " : "[ ] ") + ruleName(r.id);
      r.t.color = on ? 0xFF7CFF7C : 0xFFFFFFFF;
      r.t.screenCenter(FlxAxes.X);
    }
  }

  /** true if a toggle got tapped */
  public function updateRuleToggles():Bool
  @:privateAccess
  {
    for (r in C.ruleTexts)
    {
      if (r.t.visible && M_Screens.clicked(r.t))
      {
        if (r.id == "sudden") C.roomRules.sudden = !(C.roomRules.sudden == true);
        else if (r.id == "fast") C.roomRules.fast = !(C.roomRules.fast == true);
        else C.roomRules.sick = !(C.roomRules.sick == true);
        M_Screens.uiSound("scrollMenu", 1.0);
        refreshRules();
        return true;
      }
    }
    return false;
  }

  public function hideRuleToggles():Void
  @:privateAccess
  {
    for (r in C.ruleTexts) r.t.visible = false;
  }

  public function rulesLabel(r:Dynamic):String
  @:privateAccess
  {
    var parts:Array<Dynamic> = [];
    if (ruleOn(r, "sudden")) parts.push("SUDDEN DEATH");
    if (ruleOn(r, "fast")) parts.push("FAST ARROWS");
    if (ruleOn(r, "sick")) parts.push("SICK ONLY");
    return parts.join(" + ");
  }

  /** at the start of the song: faster arrows if the room has it on */
  public function applyRules(play:Dynamic):Void
  @:privateAccess
  {
    if (!ruleOn(C.matchRules, "fast")) return;
    for (sl in ([play.playerStrumline, play.opponentStrumline] : Array<Dynamic>))
    {
      try
      {
        sl.scrollSpeed = sl.scrollSpeed * 1.4;
      }
      catch (e:Dynamic) {}
    }
  }

  /** sudden death / sick only: ur out, ur score counts as 0 */
  public function suddenDeath(why:String):Void
  @:privateAccess
  {
    if (C.suddenDead || !C.inMatch || C.goingToResults) return;
    C.suddenDead = true;
    M_Screens.uiSound("cancelMenu", 1.0);
    C.goingToResults = true;
    C.finalScore = 0;
    C.finalMisses = M_Owner.myMisses();
    M_Network.relay({type: "done", score: 0, misses: C.finalMisses, acc: M_Chat.myAcc(), combo: M_Chat.myCombo()});
    M_Network.send({t: "result", score: 0, misses: C.finalMisses, acc: 0});
    C.noticeMsg = why;
    M_Network.later(0.05, function(t:Dynamic) {
      M_Network.goScreen("results");
    });
  }

  /** the first 3 seconds of the countdown: ur arrows press themselves + show which keys */
  public function startKeyHint(play:Dynamic):Void
  @:privateAccess
  {
    C.keyHintTime = 3;
    C.keyHintTick = 0;
    C.keyHintTexts = [];
    if (FlxG.onMobile) return; // phones use the touch buttons
    var labels = ["A\n<", "S\nv", "W\n^", "D\n>"];
    try
    {
      var notes:Array<Dynamic> = play.playerStrumline.strumlineNotes.members;
      for (i in 0...4)
      {
        var n = notes[i];
        if (n == null) continue;
        var t = new FlxText(n.x, 0, n.width, labels[i], 30);
        t.setFormat(M_Screens.digitFont(), 30, 0xFFFFFFFF, "center", FlxTextBorderStyle.OUTLINE, 0xFF000000);
        t.borderSize = 3;
        var down = false;
        try
        {
          var pref:Dynamic = Type.resolveClass("funkin.Preferences");
          down = pref.downscroll == true;
        }
        catch (e:Dynamic) {}
        t.y = down ? n.y - t.height - 10 : n.y + n.height + 10;
        t.cameras = [play.camHUD];
        play.add(t);
        C.keyHintTexts.push(t);
      }
    }
    catch (e:Dynamic) {}
  }

  public function updateKeyHint(play:Dynamic, elapsed:Float):Void
  @:privateAccess
  {
    if (C.keyHintTime < 0) return;
    C.keyHintTime = C.keyHintTime - (elapsed);
    C.keyHintTick = C.keyHintTick + (elapsed);
    var pressed = (Std.int(C.keyHintTick / 0.3) % 2) == 0 && C.keyHintTime > 0;
    try
    {
      var notes:Array<Dynamic> = play.playerStrumline.strumlineNotes.members;
      for (i in 0...4)
      {
        var n = notes[i];
        if (n == null) continue;
        if (pressed) n.playPress();
        else n.playStatic();
      }
    }
    catch (e:Dynamic) {}
    if (C.keyHintTime <= 0)
    {
      C.keyHintTime = -1;
      for (t in C.keyHintTexts)
      {
        try
        {
          FlxTween.tween(t, {alpha: 0}, 0.4);
        }
        catch (e:Dynamic) {}
      }
      C.keyHintTexts = [];
    }
  }


  public function bgIndex():Int
  @:privateAccess
  {
    // the profile screen shows the color being tried before it's saved
    if (C.bgPreview >= 0 && C.screenName == "profile") return C.bgPreview;
    return savedBgIndex();
  }

  public function savedBgIndex():Int
  @:privateAccess
  {
    M_Network.getName();
    var i:Int = C.save.data.bgColor != null ? Std.int(C.save.data.bgColor) : 0;
    if (i < 0 || i >= C.BG_NAMES.length) i = 0;
    return i;
  }

  /** the gray background picture, colored in with the color picked in the profile (NORMAL = no color = plain gray) */
  public function applyBg(bg:Dynamic):Void
  @:privateAccess
  {
    if (bg == null) return;
    var i = bgIndex();
    if (!M_Screens.safeLoad(bg, "online/home/bg")) bg.makeGraphic(FlxG.width, FlxG.height, 0xFF8A8FA8);
    bg.antialiasing = true;
    bg.color = C.BG_TINTS[i] == 0 ? 0xFFFFFFFF : C.BG_TINTS[i];
    bg.setGraphicSize(0, FlxG.height);
    bg.updateHitbox();
    if (bg.width < FlxG.width)
    {
      bg.setGraphicSize(FlxG.width);
      bg.updateHitbox();
    }
    bg.screenCenter();
  }

  public function nextBg():Void
  @:privateAccess
  {
    M_Network.getName();
    C.save.data.bgColor = (bgIndex() + 1) % C.BG_NAMES.length;
    C.save.flush();
    M_Screens.uiSound("scrollMenu", 1.0);
    applyBg(C.bgSprite);
  }

  public function agoText(ms:Dynamic):String
  @:privateAccess
  {
    // Date is blocked in scripts, so we use the servers clock (sent with every poll)
    if (ms == null || C.serverClockMs <= 0) return "?";
    try
    {
      return agoText2(ms);
    }
    catch (e:Dynamic) {}
    return "?";
  }

  public function agoText2(ms:Dynamic):String
  @:privateAccess
  {
    var nowMs:Float = C.serverClockMs + C.serverClockAge * 1000;
    var mins = Std.int((nowMs - ms) / 60000);
    if (mins < 1) return "just now";
    if (mins < 60) return mins + " min ago";
    var h = Std.int(mins / 60);
    if (h < 48) return h + "h ago";
    return Std.int(h / 24) + " days ago";
  }

  public function openInfo(name:String):Void
  @:privateAccess
  {
    closeInfo();
    C.infoOpen = true;
    C.infoName = name;
    C.infoExtra = "";
    C.lastInfo = null;
    C.ownerConfirm = "";
    var dim = new FlxSprite();
    dim.makeGraphic(FlxG.width, FlxG.height, 0xCC000000);
    var box = M_Screens.makeBox(FlxG.width - 160, FlxG.height - 80, 30);
    box.screenCenter();
    C.infoText = new FlxText(box.x + 30, box.y + 24, box.width - 60, "loading " + name + "...", 24);
    C.infoText.setFormat(M_Screens.digitFont(), 24, 0xFFFFFFFF, "left");
    var by = box.y + box.height - 80;
    C.infoMsgBtn = M_Owner.makeSmallBtn(box.x + 40, by, "MESSAGE");
    C.infoPassBtn = M_Owner.makeSmallBtn(box.x + 220, by, "RESET PASSWORD");
    C.infoRankBtn = M_Owner.makeSmallBtn(box.x + 490, by, "RESET RANK");
    C.infoEndBtn = M_Owner.makeSmallBtn(box.x + 700, by, "END MATCH");
    C.infoCloseBtn = M_Owner.makeSmallBtn(box.x + box.width - 140, by, "CLOSE");
    var by2 = by - 46;
    C.infoBanBtn = M_Owner.makeSmallBtn(box.x + 40, by2, "BAN...");
    C.infoMuteBtn = M_Owner.makeSmallBtn(box.x + 170, by2, "MUTE...");
    C.infoUnmuteBtn = M_Owner.makeSmallBtn(box.x + 310, by2, "UNMUTE");
    C.infoBadgeBtn = M_Owner.makeSmallBtn(box.x + 440, by2, "BADGE");
    C.infoRatingBtn = M_Owner.makeSmallBtn(box.x + 560, by2, "SET RATING");
    C.infoRenameBtn = M_Owner.makeSmallBtn(box.x + 740, by2, "RENAME");
    C.infoDeleteBtn = M_Owner.makeSmallBtn(box.x + 870, by2, "DELETE ACCOUNT");
    C.infoDeleteBtn.color = 0xFFFF7777;
    var by3 = by2 - 46;
    C.infoTimeoutBtn = M_Owner.makeSmallBtn(box.x + 40, by3, "TIMEOUT...");
    C.infoTimeoutBtn.color = 0xFFFFB050;
    C.infoUntimeBtn = M_Owner.makeSmallBtn(box.x + 220, by3, "REMOVE TIMEOUT");
    var allBtns:Array<Dynamic> = [C.infoMsgBtn, C.infoPassBtn, C.infoRankBtn, C.infoEndBtn, C.infoCloseBtn, C.infoBanBtn, C.infoMuteBtn, C.infoUnmuteBtn, C.infoBadgeBtn, C.infoRatingBtn, C.infoRenameBtn, C.infoDeleteBtn, C.infoTimeoutBtn, C.infoUntimeBtn];
    C.infoParts = ([dim, box, C.infoText] : Array<Dynamic>);
    for (b in allBtns) C.infoParts.push(b);
    // makeSmallBtn already added the buttons, add the rest (dim + box under them)
    for (p in ([dim, box, C.infoText] : Array<Dynamic>)) C.onlineState.add(p);
    for (b in allBtns)
    {
      C.onlineState.remove(b, true);
      C.onlineState.add(b);
    }
    M_Network.send({t: "admin_info", name: name});
  }

  public function closeInfo():Void
  @:privateAccess
  {
    for (p in C.infoParts)
    {
      try
      {
        C.onlineState.remove(p, true);
        p.destroy();
      }
      catch (e:Dynamic) {}
    }
    C.infoParts = [];
    C.infoOpen = false;
    C.infoText = null;
  }

  /** 2-press safety for the info card buttons, the question shows on the card */
  public function infoConfirm(action:String, ask:String):Bool
  @:privateAccess
  {
    if (C.ownerConfirm == action && C.ownerConfirmTime > 0)
    {
      C.ownerConfirm = "";
      return true;
    }
    C.ownerConfirm = action;
    C.ownerConfirmTime = 3;
    M_Screens.uiSound("scrollMenu", 1.0);
    C.infoExtra = ask;
    if (C.lastInfo != null) gotInfo(C.lastInfo);
    return false;
  }

  public function gotInfo(info:Dynamic):Void
  @:privateAccess
  {
    if (!C.infoOpen || C.infoText == null) return;
    C.lastInfo = info;
    var st = info.stats;
    var lines = info.name + (info.owner == true ? "  [OWNER]" : "") + (st.badge != null ? "  [" + st.badge + "]" : "") + (info.banned == true ? "  [BANNED]" : "") + (info.timedOut != null ? "  [TIMED OUT " + info.timedOut + "]" : "") + (info.muted != null ? "  [MUTED " + info.muted + "]" : "") + "\n\n";
    lines += "status: " + (info.online == true ? info.status : "offline (last seen " + agoText(info.lastSeen) + ")") + "\n";
    if (info.online == true) lines += "online for: " + info.onlineFor + " min   |   device: " + (info.device != null ? info.device : "?") + "\n";
    if (info.roomCode != null) lines += "private room code: " + info.roomCode + "\n";
    if (info.match != null) lines += "in a match vs " + info.opponent + " (" + info.match + ")\n";
    lines += "\nrank: " + st.rank + " " + st.rating + "   |   " + st.w + "W " + st.l + "L   |   streak " + st.streak + " (best " + st.best + ")\n";
    lines += "ranked games: " + info.games + "   |   friends: " + info.friends + "\n";
    lines += "account made: " + agoText(info.created) + "   |   logged in on " + info.devices + " device(s)\n";
    lines += "\npasswords are stored scrambled, nobody can read them (not even the owner).\nRESET PASSWORD makes a new one u can give them.";
    if (C.infoExtra != "") lines += "\n\n" + C.infoExtra;
    C.infoText.text = lines;
    C.infoEndBtn.alpha = info.match != null ? 1 : 0.35;
  }

  public function updateInfo():Void
  @:privateAccess
  {
    if (C.loginOpen)
    {
      M_Screens3.updateLogin(FlxG.elapsed);
      return;
    }
    if (C.ownerConfirmTime > 0) (C.ownerConfirmTime = C.ownerConfirmTime - (FlxG.elapsed));
    if (M_Screens.clicked(C.infoCloseBtn) || M_Screens.backPressed())
    {
      closeInfo();
      return;
    }
    if (M_Screens.clicked(C.infoMsgBtn))
    {
      M_Screens2.openPopup("dm", false);
      return;
    }
    if (M_Screens.clicked(C.infoPassBtn))
    {
      if (!infoConfirm("pass:" + C.infoName, "press RESET PASSWORD again to reset " + C.infoName + "s password")) return;
      M_Network.send({t: "admin_resetpass", name: C.infoName});
      return;
    }
    if (M_Screens.clicked(C.infoRankBtn))
    {
      if (!infoConfirm("rank:" + C.infoName, "press RESET RANK again to reset " + C.infoName + "s rank")) return;
      M_Network.send({t: "admin_resetrank", name: C.infoName});
      return;
    }
    if (M_Screens.clicked(C.infoEndBtn))
    {
      if (!infoConfirm("end:" + C.infoName, "press END MATCH again to end " + C.infoName + "s match")) return;
      M_Network.send({t: "admin_endmatch", name: C.infoName});
      return;
    }
    if (M_Screens.clicked(C.infoTimeoutBtn)) M_Screens2.openPopup("timeout", false);
    else if (M_Screens.clicked(C.infoUntimeBtn)) M_Network.send({t: "admin_timeout", name: C.infoName, off: true});
    else if (M_Screens.clicked(C.infoBanBtn)) M_Screens2.openPopup("ban", false);
    else if (M_Screens.clicked(C.infoMuteBtn)) M_Screens2.openPopup("mute", false);
    else if (M_Screens.clicked(C.infoUnmuteBtn)) M_Network.send({t: "admin_mute", name: C.infoName, off: true});
    else if (M_Screens.clicked(C.infoBadgeBtn)) M_Screens2.openPopup("badge", false);
    else if (M_Screens.clicked(C.infoRatingBtn)) M_Screens2.openPopup("rating", false);
    else if (M_Screens.clicked(C.infoRenameBtn)) M_Screens2.openPopup("rename", false);
    else if (M_Screens.clicked(C.infoDeleteBtn))
    {
      if (!infoConfirm("del:" + C.infoName, "press DELETE ACCOUNT again to delete " + C.infoName + " FOREVER (cant undo)")) return;
      M_Network.send({t: "admin_delete", name: C.infoName});
      closeInfo();
    }
  }

  public function buildOServer():Void
  @:privateAccess
  {
    C.loginOpen = false;
    C.loginParts = [];
    C.infoOpen = false;
    C.infoParts = [];
    C.osRows = [];
    C.osSel = 0;
    C.osTimer = 0;
    var title = M_Screens.bigText(0, 10, "SERVER");
    title.screenCenter(FlxAxes.X);
    title.color = 0xFFFFD84A;
    C.onlineState.add(title);
    C.osTabs = [];
    var names = ["MATCHES", "STATS", "REPORTS", "SETTINGS"];
    var x:Float = 120;
    for (n in names)
    {
      var t = M_Owner.makeSmallBtn(x, 82, n);
      t.ID = C.osTabs.length;
      C.osTabs.push(t);
      x += t.width + 60;
    }
    var dark = new FlxSprite(40, 115);
    dark.makeGraphic(FlxG.width - 80, C.OS_ROWS * 36 + 20, 0x00000000);
    C.onlineState.add(dark);
    for (i in 0...C.OS_ROWS)
    {
      var t = new FlxText(60, 125 + i * 36, FlxG.width - 120, "", 22);
      t.setFormat(M_Screens.digitFont(), 22, 0xFFFFFFFF, "left");
      C.onlineState.add(t);
      C.osRows.push(t);
    }
    C.osText = new FlxText(60, 125, FlxG.width - 120, "", 24);
    C.osText.setFormat(M_Screens.digitFont(), 24, 0xFFFFFFFF, "left");
    C.onlineState.add(C.osText);
    var by = 115 + C.OS_ROWS * 36 + 40;
    C.osBtnA = M_Owner.makeSmallBtn(80, by, "");
    C.osBtnB = M_Owner.makeSmallBtn(460, by, "");
    C.osBtnC = M_Owner.makeSmallBtn(840, by, "");
    C.osStatus = M_Screens.makeText(FlxG.height - 50, "", 22);
    C.onlineState.add(C.osStatus);
    M_Screens.addBackButton();
    setOsPage(C.osPage);
  }

  public function setOsPage(p:String):Void
  @:privateAccess
  {
    C.osPage = p;
    C.osSel = 0;
    C.osData = [];
    for (t in C.osTabs) t.color = (["matches", "stats", "reports", "settings"][t.ID] == p) ? 0xFF7CFF7C : 0xFFFFD84A;
    C.osText.visible = p == "stats";
    for (r in C.osRows) r.visible = p != "stats";
    C.osBtnA.text = p == "matches" ? "WATCH [W]" : (p == "reports" ? "PLAYER INFO [I]" : (p == "settings" ? "CHANGE [ENTER]" : ""));
    C.osBtnB.text = p == "matches" ? "END MATCH [E]" : (p == "reports" ? "CLEAR [C]" : (p == "settings" ? "BLOCK A MOD [B]" : ""));
    C.osBtnC.text = p == "reports" ? "CLEAR ALL" : (p == "settings" ? "BLOCK A WORD [W]" : "");
    renderOs();
    osRefresh();
  }

  public function osRefresh():Void
  @:privateAccess
  {
    if (!C.connected) return;
    if (C.osPage == "matches") M_Network.send({t: "admin_matches"});
    else if (C.osPage == "stats") M_Network.send({t: "admin_stats"});
    else if (C.osPage == "reports") M_Network.send({t: "admin_reports"});
    else M_Network.send({t: "admin_settings"});
  }

  public function osGot(t:String, data:Dynamic):Void
  @:privateAccess
  {
    if (C.screenName != "oserver" || C.osText == null) return;
    if (t == "admin_matches" && C.osPage == "matches") (C.osData = data);
    else if (t == "admin_reports" && C.osPage == "reports")
    {
      C.osData = data;
      C.osData.reverse(); // newest first
    }
    else if (t == "admin_settings")
    {
      C.osSettings = data;
      if (C.osPage != "settings") return;
      C.osData = [{kind: "maint"}, {kind: "news"}, {kind: "gclear"}];
      var mods:Array<Dynamic> = data.blockedMods;
      if (mods != null) for (m in mods) C.osData.push({kind: "mod", mod: m});
      var words:Array<Dynamic> = data.blockedWords;
      if (words != null) for (w in words) C.osData.push({kind: "word", word: w});
    }
    else if (t == "admin_stats" && C.osPage == "stats")
    {
      var st = data;
      var lines = "online rn: " + st.online + "   |   searching: " + st.searching + "   |   matches: " + st.matches + "   |   private rooms: " + st.rooms + "\n\n";
      lines += "TODAY: most online at once: " + st.peak + "   |   matches: " + st.matchesToday + "   |   new accounts: " + st.newAccounts + "\n\n";
      lines += "accounts: " + st.accounts + "   |   banned: " + st.banned + "   |   server up for " + st.upMins + " min\n\n";
      lines += "MOST PLAYED TODAY:\n";
      var top:Array<Dynamic> = st.topSongs;
      if (top == null || top.length == 0) lines += "  nothing yet";
      else for (i in 0...top.length) lines += "  " + (i + 1) + ". " + top[i][0] + "  (" + top[i][1] + "x)\n";
      C.osText.text = lines;
      return;
    }
    else return;
    if (C.osSel >= C.osData.length) (C.osSel = C.osData.length > 0 ? C.osData.length - 1 : 0);
    renderOs();
  }

  public function renderOs():Void
  @:privateAccess
  {
    if (C.osPage == "stats") return;
    var off = C.osSel >= C.OS_ROWS ? C.osSel - C.OS_ROWS + 1 : 0; // scroll so the selected row shows
    (C.osOff = off);
    for (r in 0...C.osRows.length)
    {
      var row:Dynamic = C.osRows[r];
      var i = r + off;
      if (i >= C.osData.length)
      {
        row.visible = r == 0 && C.osData.length == 0;
        if (r == 0 && C.osData.length == 0)
        {
          row.text = C.osPage == "matches" ? "  no matches rn" : (C.osPage == "reports" ? "  no reports" : "  loading...");
          row.color = 0xFFAAAAAA;
          row.alpha = 1;
        }
        continue;
      }
      var d = C.osData[i];
      var line = "";
      if (C.osPage == "matches")
      {
        line = d.a + " vs " + d.b + "  |  " + d.song + "  |  " + d.sa + " - " + d.sb + "  |  " + (d.bestOf == 1 ? "normal" : "bo3 " + d.wa + "-" + d.wb)
          + "  |  " + (d.ranked == true ? "ranked" : "private") + (d.watchers > 0 ? "  |  " + d.watchers + " watching" : "");
        row.color = 0xFFFFFFFF;
      }
      else if (C.osPage == "reports")
      {
        var cnt = 0;
        for (x in C.osData) if (("" + x.name).toLowerCase() == ("" + d.name).toLowerCase()) cnt++;
        line = d.from + " reported " + d.name + (cnt > 1 ? " [" + cnt + " reports]" : "") + ": " + (d.reason != "" ? d.reason : "(no reason)") + "   (" + agoText(d.at) + ")";
        row.color = 0xFFFFB0B0;
      }
      else
      {
        if (d.kind == "maint")
        {
          var on = C.osSettings != null && C.osSettings.maintenance == true;
          line = "MAINTENANCE: " + (on ? "ON (nobody can play)" : "OFF");
          row.color = on ? 0xFFFF7777 : 0xFF7CFF7C;
        }
        else if (d.kind == "gclear")
        {
          line = "CLEAR GLOBAL CHAT (deletes every message)";
          row.color = 0xFFFFB0B0;
        }
        else if (d.kind == "news")
        {
          var n = C.osSettings != null ? C.osSettings.news : null;
          line = "NEW POPUP TEXT: " + (n != null ? n.text : "(the normal one)");
          row.color = 0xFFFFFFFF;
        }
        else if (d.kind == "word")
        {
          line = "BLOCKED WORD: " + d.word + "   (CHANGE = unblock)";
          row.color = 0xFFFFB0B0;
        }
        else
        {
          line = "BLOCKED MOD: " + d.mod + "   (CHANGE = unblock)";
          row.color = 0xFFFFB0B0;
        }
      }
      row.visible = true;
      row.text = (i == C.osSel ? "> " : "  ") + line;
      row.alpha = (i == C.osSel ? 1.0 : 0.7);
    }
  }

  public function osSay(msg:String):Void
  @:privateAccess
  {
    if (C.osStatus != null) C.osStatus.text = msg;
  }

  public function updateOServer(elapsed:Float):Void
  @:privateAccess
  {
    if (C.infoOpen)
    {
      updateInfo();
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
      M_Network.goScreen("owner");
      return;
    }
    if (C.ownerConfirmTime > 0) (C.ownerConfirmTime = C.ownerConfirmTime - (elapsed));
    C.osTimer = C.osTimer + (elapsed);
    if (C.osTimer > (C.osPage == "matches" ? 2 : 5))
    {
      C.osTimer = 0;
      osRefresh();
    }
    for (t in C.osTabs)
    {
      if (M_Screens.clicked(t))
      {
        M_Screens.uiSound("scrollMenu", 1.0);
        setOsPage(["matches", "stats", "reports", "settings"][t.ID]);
        return;
      }
    }
    if (FlxG.keys.anyJustPressed([9])) // TAB = next page
    {
      var pages = ["matches", "stats", "reports", "settings"];
      setOsPage(pages[(pages.indexOf(C.osPage) + 1) % pages.length]);
      return;
    }
    if (FlxG.keys.anyJustPressed([38]) && C.osSel > 0)
    {
      C.osSel = C.osSel - 1;
      renderOs();
    }
    if (FlxG.keys.anyJustPressed([40]) && C.osSel < C.osData.length - 1)
    {
      C.osSel = C.osSel + 1;
      renderOs();
    }
    for (i in 0...C.osRows.length)
    {
      if (C.osRows[i].visible && M_Screens.clicked(C.osRows[i]) && i + C.osOff < C.osData.length)
      {
        C.osSel = i + C.osOff;
        renderOs();
      }
    }
    var d = C.osSel < C.osData.length ? C.osData[C.osSel] : null;
    var a = M_Screens.clicked(C.osBtnA);
    var b = M_Screens.clicked(C.osBtnB);
    var c = M_Screens.clicked(C.osBtnC);
    if (C.osPage == "matches" && d != null)
    {
      if (a || FlxG.keys.anyJustPressed([87]))
      {
        C.specTarget = "" + d.a;
        C.specReturn = "oserver";
        M_Network.goScreen("spec");
      }
      else if (b || FlxG.keys.anyJustPressed([69]))
      {
        if (C.ownerConfirm == "osend" && C.ownerConfirmTime > 0)
        {
          C.ownerConfirm = "";
          M_Network.send({t: "admin_endmatch", name: d.a});
          osSay("ending " + d.a + " vs " + d.b + "...");
        }
        else
        {
          C.ownerConfirm = "osend";
          C.ownerConfirmTime = 3;
          osSay("press END MATCH again to end " + d.a + " vs " + d.b);
        }
      }
    }
    else if (C.osPage == "reports")
    {
      if (d != null && (a || FlxG.keys.anyJustPressed([73]))) openInfo("" + d.name);
      else if (d != null && (b || FlxG.keys.anyJustPressed([67]))) M_Network.send({t: "admin_clear_report", at: d.at, from: d.from});
      else if (c) M_Network.send({t: "admin_clear_report", all: true});
    }
    else if (C.osPage == "settings")
    {
      if (b || FlxG.keys.anyJustPressed([66]))
      {
        M_Screens2.openPopup("blockmod", false);
        return;
      }
      if (c || FlxG.keys.anyJustPressed([87]))
      {
        M_Screens2.openPopup("blockword", false);
        return;
      }
      if (d != null && (a || M_Screens.keyAccept()))
      {
        if (d.kind == "maint") M_Network.send({t: "admin_settings", maintenance: !(C.osSettings != null && C.osSettings.maintenance == true)});
        else if (d.kind == "news") M_Screens2.openPopup("news", false);
        else if (d.kind == "gclear")
        {
          if (C.ownerConfirm == "gclear" && C.ownerConfirmTime > 0)
          {
            C.ownerConfirm = "";
            M_Network.send({t: "admin_gchat_clear"});
          }
          else
          {
            C.ownerConfirm = "gclear";
            C.ownerConfirmTime = 3;
            osSay("press again to clear the global chat");
          }
        }
        else if (d.kind == "word") M_Network.send({t: "admin_settings", unblockWord: d.word});
        else M_Network.send({t: "admin_settings", unblockMod: d.mod});
        M_Screens.uiSound("confirmMenu", 1.0);
      }
    }
  }

  /** "30m" "2h" "1d" "7d" -> minutes (0 = forever) */
  public function parseDuration(t:String):Int
  @:privateAccess
  {
    t = M_Screens2.trimStr(t).toLowerCase();
    if (t == "" || t == "0" || t == "forever" || t == "perm") return 0;
    var num = Std.parseFloat(t);
    if (Math.isNaN(num)) return 0;
    var unit = t.charAt(t.length - 1);
    if (unit == "d") return Std.int(num * 1440);
    if (unit == "h") return Std.int(num * 60);
    return Std.int(num); // minutes
  }
}
