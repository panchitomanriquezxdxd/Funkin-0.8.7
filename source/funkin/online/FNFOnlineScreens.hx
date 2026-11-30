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

// SCREENS (part 1)
// small helpers every menu uses + the home screen.
//
// makeText / bigText / styledBox / plainPfp = make text, boxes, profile pics
// clicked(thing) = true when u tap/click it
// buildScreen() / updateScreen() = the list of all screens, add a new screen there
// homeImg("name", x, y) = loads a pic from images/online/home
// buildMenu() = the home screen. button spots (x/y) are in here
// digitFont() = the DS-DIGIT font
//
// sections in here: ui, screens

class FNFOnlineScreens
{
  public function new() {}

  // links to the main file (C = all the shared variables) and the other parts
  public var C:FNFOnline = null;
  public var M_Chat:FNFOnlineChat = null;
  public var M_Colors:FNFOnlineColors = null;
  public var M_Lobbies:FNFOnlineLobbies = null;
  public var M_Network:FNFOnlineNetwork = null;
  public var M_Owner:FNFOnlineOwner = null;
  public var M_Profile:FNFOnlineProfile = null;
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
    M_Chat = C.M_Chat;
    M_Colors = C.M_Colors;
    M_Lobbies = C.M_Lobbies;
    M_Network = C.M_Network;
    M_Owner = C.M_Owner;
    M_Profile = C.M_Profile;
    M_Screens2 = C.M_Screens2;
    M_Screens3 = C.M_Screens3;
    M_Songs = C.M_Songs;
    M_Spectate = C.M_Spectate;
    M_Stickers = C.M_Stickers;
  }


  // ------------------------------------------------------------------ ui helpers

  /**
   * An animated arrow from darkArrows. Up / down use their own up / down animations; left / right use the right
   * idle (flipped for left) with their own press animations. Falls back to a plain triangle if the atlas is missing.
   */
  public function makeArrow(dir:String, scale:Float):Dynamic
  @:privateAccess
  {
    var a = new FlxSprite();
    var ok = false;
    try
    {
      a.frames = Paths.getSparrowAtlas("online/darkArrows");
      if (dir == "up" || dir == "down")
      {
        a.animation.addByPrefix("idle", dir == "up" ? "idleLoopUp" : "idleLoopDown", 10, true);
        a.animation.addByPrefix("press", dir + "JustPressed", 24, false);
        a.animation.addByPrefix("held", dir + "PressedIdle", 24, true);
      }
      else
      {
        // the sheet keeps BOTH side idle loops under "idleLoopRight": frames 0-5 are the right arrow, 6-11 the left one
        a.animation.addByIndices("idle", "idleLoopRight", dir == "left" ? [6, 7, 8, 9, 10, 11] : [0, 1, 2, 3, 4, 5], "", 10, true);
        a.animation.addByPrefix("press", dir + "JustPressed", 24, false);
        a.animation.addByPrefix("held", dir + "PressedIdle", 24, true);
      }
      a.animation.play("idle");
      ok = a.frameWidth > 0;
    }
    catch (e:Dynamic)
    {
      trace("FNFOnline: darkArrows failed: " + e);
    }
    if (ok)
    {
      a.scale.set(scale, scale);
      a.updateHitbox();
    }
    else
    {
      a = new FlxSprite();
      a.makeGraphic(64, 44, 0xFF3A3D57); // stand-in so the button still works
    }
    a.antialiasing = true;
    return a;
  }

  /** the arrow's press animation (back to its idle loop by tickArrow) */
  public function arrowPress(a:Dynamic):Void
  @:privateAccess
  {
    try
    {
      if (a != null && a.animation != null && a.animation.getByName("press") != null) a.animation.play("press", true);
    }
    catch (e:Dynamic) {}
  }

  /**
   * Every frame, like the PLAY button: a finger (or the mouse) held on the arrow plays its press animation and then
   * keeps the pressed look; let go and it's back to its idle loop. (A keyboard press plays the press animation once.)
   */
  public function tickArrow(a:Dynamic):Void
  @:privateAccess
  {
    try
    {
      if (a == null || a.animation == null || !a.visible) return;
      var n:String = a.animation.name;
      var holding:Bool = TouchUtil.pressed && tapOver(a);
      if (holding)
      {
        if (n == "idle") a.animation.play("press", true);
        else if (n == "press" && a.animation.finished && a.animation.getByName("held") != null) a.animation.play("held");
      }
      else if (n == "held" || (n == "press" && (a.animation.finished || TouchUtil.justReleased))) a.animation.play("idle");
    }
    catch (e:Dynamic) {}
  }

  /**
   * The part of the screen that shows on the monitor's dark screen. The monitor camera shows the whole width,
   * but only about the middle 1170 game pixels land on the screen part; things near the edges ended up on the frame.
   */
  public function safeL():Float
  @:privateAccess
  {
    return Math.max(40, FlxG.width / 2 - 555);
  }

  public function safeR():Float
  @:privateAccess
  {
    return Math.min(FlxG.width - 40, FlxG.width / 2 + 555);
  }

  /**
   * A menu sound that keeps playing when the screen changes. Every online screen is its own state, and a normal
   * sound is stopped when the state switches, which cut the confirm sound off the moment a button opened a menu.
   */
  public function uiSound(key:String, vol:Float):Void
  @:privateAccess
  {
    try
    {
      FunkinSound.load(Paths.sound(key), vol, false, true, true, true);
      return;
    }
    catch (e:Dynamic) {}
    try
    {
      FunkinSound.playOnce(Paths.sound(key), vol);
    }
    catch (e:Dynamic) {}
  }

  public function makeText(y:Float, str:String, size:Int):Dynamic
  @:privateAccess
  {
    var t = new FlxText(0, y, FlxG.width, str, size);
    t.setFormat(lcdFont(), size, 0xFFFFFFFF, "center", FlxTextBorderStyle.OUTLINE, 0xFF000000);
    t.borderSize = 2;
    return t;
  }

  /** popups: navy panel with a thick black outline (same style as the home screen art) */
  public function makeBox(w:Int, h:Int, radius:Int):Dynamic
  @:privateAccess
  {
    return styledBox(w, h, 0xFF262B45, 8);
  }

  /** big titles + button words: the digital font, big, with a thick outline (no FNF letters) */
  public function bigText(x:Float, y:Float, str:String):Dynamic
  @:privateAccess
  {
    var t = new FlxText(x, y, 0, str, 62);
    t.setFormat(bigFont(), 62, 0xFFFFFFFF, "left", FlxTextBorderStyle.OUTLINE, 0xFF000000);
    t.borderSize = 4;
    t.antialiasing = true;
    return t;
  }

  /** a rounded box with a black outline */
  public function styledBox(w:Int, h:Int, fill:Int, ?line:Int):Dynamic
  @:privateAccess
  {
    if (line == null) line = 6;
    var b = new FlxSprite();
    b.makeGraphic(w, h, 0x00000000, true);
    var r = Std.int(Math.min(26, h / 3));
    FlxSpriteUtil.drawRoundRect(b, line / 2, line / 2, w - line, h - line, r, r, fill, {thickness: line, color: 0xFF000000});
    b.antialiasing = true;
    return b;
  }

  /** a profile picture in the yellow frame, with a name under it. returns the parts */
  public function pfpCard(x:Float, y:Float, size:Float, pfp:String, name:String, ?sub:String):Array<Dynamic>
  @:privateAccess
  {
    var parts = plainPfp(x, y, size, pfp == null ? "default1" : pfp);
    var n = new FlxText(x - 60, y + size + 4, size + 120, name, Std.int(Math.max(20, size / 6)));
    n.setFormat(digitFont(), Std.int(Math.max(20, size / 6)), 0xFFFFFFFF, "center", FlxTextBorderStyle.OUTLINE, 0xFF000000);
    n.borderSize = 2;
    C.onlineState.add(n);
    parts.push(n);
    if (sub != null && sub != "")
    {
      var st = new FlxText(x - 80, n.y + n.height, size + 160, sub, 18);
      st.setFormat(digitFont(), 18, 0xFFFFD84A, "center", FlxTextBorderStyle.OUTLINE, 0xFF000000);
      st.borderSize = 2;
      C.onlineState.add(st);
      parts.push(st);
    }
    return parts;
  }

  /** a profile picture with a simple black outline (no frame). returns [outline, picture] like putFrame */
  public function plainPfp(x:Float, y:Float, size:Float, pfp:String):Array<Dynamic>
  @:privateAccess
  {
    var line:Int = Std.int(Math.max(4, size / 30));
    var pic = new FlxSprite(x, y);
    M_Profile.loadPfpInto(pic, pfp);
    pic.antialiasing = true;
    pic.setGraphicSize(Std.int(size), Std.int(size));
    pic.updateHitbox();
    pic.x = x;
    pic.y = y;
    var ol = new FlxSprite(x, y);
    ol.makeGraphic(Std.int(size), Std.int(size), 0x00000000, true);
    FlxSpriteUtil.drawRect(ol, line / 2, line / 2, size - line, size - line, 0x00000000, {thickness: line, color: 0xFF000000});
    C.onlineState.add(pic);
    C.onlineState.add(ol);
    return [ol, pic];
  }

  public function pfpOfProfile(p:Dynamic):String
  @:privateAccess
  {
    try
    {
      if (p != null && p.pfp != null && (C.PFP_LIST.indexOf("" + p.pfp) >= 0 || M_Profile.isRemotePfp("" + p.pfp))) return "" + p.pfp;
    }
    catch (e:Dynamic) {}
    return "default1";
  }

  // TouchUtil = the game's own tap helper, uses touch on phones and the mouse on pc
  // (FlxG.mouse on phones is offset, thats why taps missed before)
  public function clicked(spr:Dynamic):Bool
  @:privateAccess
  {
    if (spr == null || !spr.visible) return false;
    if (!TouchUtil.justReleased) return false;
    return tapOver(spr);
  }

  public function tapOver(spr:Dynamic):Bool
  @:privateAccess
  {
    if (spr == null) return false;
    if (monitorOn())
    {
      try
      {
        // stuff outside the monitor camera (bg, phone back button) uses the normal check
        var cams:Array<Dynamic> = spr.cameras;
        if (cams == null || cams.indexOf(C.uiCam) >= 0)
        {
          // check with our math AND the games own camera math (whichever matches how its drawn), a bit of padding too
          var pad:Float = 6;
          var pt = pointerWorld();
          if (pt != null && pt.x >= spr.x - pad && pt.x < spr.x + spr.width + pad && pt.y >= spr.y - pad && pt.y < spr.y + spr.height + pad) return true;
          var p2:Dynamic = null;
          try
          {
            p2 = (FlxG.onMobile && TouchUtil.touch != null) ? TouchUtil.touch.getWorldPosition(C.uiCam) : FlxG.mouse.getWorldPosition(C.uiCam);
          }
          catch (e:Dynamic) {}
          if (p2 != null && p2.x >= spr.x - pad && p2.x < spr.x + spr.width + pad && p2.y >= spr.y - pad && p2.y < spr.y + spr.height + pad) return true;
          return false;
        }
      }
      catch (e:Dynamic) {}
    }
    return TouchUtil.overlapsComplex(spr);
  }

  public function anyClick():Bool
  @:privateAccess
  {
    return TouchUtil.justReleased;
  }

  /** back from the keyboard, the BKSP picture on pc, or the phone back button */
  public function backPressed():Bool
  @:privateAccess
  {
    if (C.backTapped)
    {
      C.backTapped = false;
      return true;
    }
    return keyBack() || clicked(C.backBtn);
  }

  public function keyAccept():Bool
  @:privateAccess
  {
    return FlxG.keys.anyJustPressed([13, 32]); // enter, space
  }

  public function keyBack():Bool
  @:privateAccess
  {
    return FlxG.keys.anyJustPressed([27, 8]); // esc, backspace
  }

  /** the discord logo IS the button. bottom left corner */
  public function makeDiscordButton():Dynamic
  @:privateAccess
  {
    var b = new FlxSprite();
    b.loadGraphic(Paths.image("online/discord"));
    b.setGraphicSize(90, 90);
    b.updateHitbox();
    b.antialiasing = true;
    b.x = 24;
    b.y = FlxG.height - b.height - 24;
    return b;
  }

  public function openDiscord():Void
  @:privateAccess
  {
    uiSound("confirmMenu", 1.0);
    try
    {
      FlxG.openURL(C.DISCORD_URL);
    }
    catch (e:Dynamic) {}
  }

  public function addBg():Void
  @:privateAccess
  {
    var bg = new FlxSprite();
    M_Colors.applyBg(bg);
    C.bgSprite = bg;
    C.onlineState.add(bg);
    bg.cameras = [FlxG.camera];
    C.uiCam = null;
    if (C.screenName == "menu") return; // the home screen draws its own monitor
    if (C.screenName == "chat" && C.chatGlobal)
    {
      addComputer();
      return;
    }
    // every other screen happens inside the monitor: the monitor stays normal size,
    // the whole screen gets drawn smaller by a 2nd camera that sits in the monitors dark part
    try
    {
      var mon = new FlxSprite(112 + layoutShift(), -18);
      mon.loadGraphic(Paths.image("online/home/screen"));
      mon.antialiasing = true;
      mon.cameras = [FlxG.camera];
      C.onlineState.add(mon);
      // dark part of the monitor: x 146..1152, y 0..570 (1006 x 570)
      // a bit bigger than "fit everything": the screens keep their stuff away from the edges anyway
      var z:Float = 0.86;
      // the camera box sits in the dark part. flixel draws a zoomed out camera from its middle,
      // so scroll it so the screens top left lands in the boxes top left
      var wantX = 649 + layoutShift() - (FlxG.width / 2) * z; // middle of the screen = middle of the monitor
      var wantY:Float = -11;
      // normal size camera, then zoom out: flixel shrinks the picture toward the cameras middle,
      // so the camera itself goes up-left by the part that shrank (its edges are off the monitor, nothing is drawn there)
      var cam = new FlxCamera(Math.round(wantX - FlxG.width * (1 - z) / 2), Math.round(wantY - FlxG.height * (1 - z) / 2) + 40, FlxG.width, FlxG.height, 1);
      cam.zoom = z;
      // where the screens (0,0) ends up + how much smaller it is (used for taps)
      (C.uiZoom = z);
      C.uiOX = cam.x + FlxG.width * (1 - z) / 2;
      C.uiOY = cam.y + FlxG.height * (1 - z) / 2;
      cam.bgColor = 0x00000000;
      FlxG.cameras.add(cam, true);
      FlxG.cameras.setDefaultDrawTarget(FlxG.camera, false);
      C.uiCam = cam;
    }
    catch (e:Dynamic)
    {
      trace("FNFOnline: monitor camera failed: " + e);
      C.uiCam = null;
    }
  }

  /** global chat: its own background + a floating chatbox (images/online/home/chatbg + chatbox).
   *  chatbox.png is 1920x1080 and is scaled to the screen height. Everything is laid out at normal size on top of it (no camera). */
  public function gcS():Float
  @:privateAccess
  {
    return FlxG.height / 1080 * 0.82; // 0.82 = how big the chatbox is on screen (smaller number = smaller box)
  }

  public function gcY():Float
  @:privateAccess
  {
    return (FlxG.height - 1080 * gcS()) / 2;
  }

  public function gcX():Float
  @:privateAccess
  {
    return (FlxG.width - 1920 * gcS()) / 2; // where the chatbox picture starts
  }

  // dark message panel inside the box (picture px 280..1640, 135..872)
  public function gcPanelL():Float { return gcX() + 280 * gcS(); }
  public function gcPanelR():Float { return gcX() + 1640 * gcS(); }
  public function gcPanelT():Float { return gcY() + 135 * gcS(); }
  public function gcPanelB():Float { return gcY() + 872 * gcS(); }
  // the two grey slots under the panel: left = typing box + sticker button, right = SEND
  public function gcSlotT():Float { return gcY() + 895 * gcS(); }
  public function gcSlotH():Float { return 127 * gcS(); } // the part of the grey slots that shows (the picture fades out under it)
  public function gcSlotL0():Float { return gcX() + 276 * gcS(); }
  public function gcSlotL1():Float { return gcX() + 1128 * gcS(); }
  public function gcSlotR0():Float { return gcX() + 1146 * gcS(); }
  public function gcSlotR1():Float { return gcX() + 1644 * gcS(); }

  public function addComputer():Void
  @:privateAccess
  {
    try
    {
      if (!safeLoad(C.bgSprite, "online/home/chatbg")) C.bgSprite.makeGraphic(FlxG.width, FlxG.height, 0xFF2A2218);
      C.bgSprite.setGraphicSize(0, FlxG.height);
      C.bgSprite.updateHitbox();
      if (C.bgSprite.width < FlxG.width)
      {
        C.bgSprite.setGraphicSize(FlxG.width);
        C.bgSprite.updateHitbox();
      }
      C.bgSprite.screenCenter();
      C.bgSprite.color = 0xFFFFFFFF;
      var box = new FlxSprite();
      if (!safeLoad(box, "online/home/chatbox")) box.makeGraphic(1920, 1080, 0xFF1A1A1A);
      box.antialiasing = true;
      box.setGraphicSize(Std.int(1920 * gcS()), Std.int(1080 * gcS()));
      box.updateHitbox();
      box.x = gcX();
      box.y = gcY();
      box.cameras = [FlxG.camera];
      C.onlineState.add(box);
    }
    catch (e:Dynamic)
    {
      trace("FNFOnline: chatbox failed: " + e);
    }
    C.uiCam = null;
    C.uiZoom = 1;
    C.uiOX = 0;
    C.uiOY = 0;
  }

  /** the chat's left / right edge: the computer screen in global chat, the monitor's screen otherwise */
  public function chatL():Float
  @:privateAccess
  {
    return C.chatGlobal ? gcPanelL() + 12 : safeL();
  }

  public function chatR():Float
  @:privateAccess
  {
    return C.chatGlobal ? gcPanelR() - 12 : safeR();
  }

  /** where the finger / mouse is, in the shrunk screens coordinates (our own math, same as how its drawn) */
  public function pointerWorld():Dynamic
  @:privateAccess
  {
    var sx:Float = -1;
    var sy:Float = -1;
    var got = false;
    try
    {
      if (FlxG.onMobile && TouchUtil.touch != null)
      {
        var p = TouchUtil.touch.getScreenPosition(FlxG.camera);
        sx = p.x;
        sy = p.y;
        got = true;
      }
    }
    catch (e:Dynamic) {}
    if (!got)
    {
      try
      {
        sx = FlxG.mouse.screenX;
        sy = FlxG.mouse.screenY;
        got = true;
      }
      catch (e:Dynamic) {}
    }
    if (!got) return null;
    return {x: (sx - C.uiOX) / C.uiZoom, y: (sy - C.uiOY) / C.uiZoom};
  }

  public function monitorOn():Bool
  @:privateAccess
  {
    return C.uiCam != null && C.onlineState != null && FlxG.state == C.onlineState;
  }

  public function addBackButton():Void
  @:privateAccess
  {
    C.backTapped = false;
    if (FlxG.onMobile)
    {
      // same back button the main menu uses on phones
      (C.backBtn = null);
      try
      {
        C.onlineState.addBackButton(FlxG.width - 230, (C.screenName == "chat" && C.chatGlobal) ? 10 : FlxG.height - 200, 0xFFFFFFFF, function() {
          C.backTapped = true;
        }, 1.0);
        // keep the phone back button full size (it checks taps on the normal camera)
        try
        {
          if (C.uiCam != null) C.onlineState.backButton.cameras = [FlxG.camera];
        }
        catch (e:Dynamic) {}
        return;
      }
      catch (e:Dynamic) {}
    }
    C.backBtn = new FlxSprite();
    C.backBtn.loadGraphic(Paths.image("online/back"));
    C.backBtn.x = FlxG.width - C.backBtn.width - 30;
    C.backBtn.y = 15;
    C.onlineState.add(C.backBtn);
  }

  // ------------------------------------------------------------------ screens

  public function buildScreen():Void
  @:privateAccess
  {
    // forget texts from the last screen (they got destroyed with it)
    (C.inviteOpen = false);
    C.invParts = [];
    C.deviceOpen = false;
    C.devParts = [];
    C.frameSpr = null;
    C.frameName = null;
    C.profBtns = [];
    C.profStatus = null;
    C.profFrame = null;
    C.ruleTexts = [];
    C.boxPairs = [];
    C.lobbyFrameParts = [];
    C.codeBox = null;
    C.startRoomBtn = null;
    C.chatNameHits = [];
    M_Network.playOnlineMusic();
    C.playedNames = [];
    C.cardOpen = false;
    C.cardParts = [];
    C.cardBtns = [];
    C.chatSprites = [];
    C.chatPickerOpen = false;
    C.chatPickerParts = [];
    C.chatPickerItems = [];
    C.chatTypeBox = null;
    C.chatTypeText = null;
    C.chatSendBox = null;
    C.chatDraftPreview = null;
    C.chatStatus = null;
    C.friendsStatusText = null;
    C.tabFriends = null;
    C.tabRequests = null;
    C.ranksText = null;
    C.ranksMeText = null;
    C.ranksPanel = null;
    C.ranksRows = [];
    C.specStatus = null;
    C.specLeft = null;
    C.resultsTitle = null;
    C.chatReportBtn = null;
    C.statusText = null;
    C.waitLabel = null;
    C.userText = null;
    C.noticeText = null;
    C.onlineCountText = null;
    C.shopBtn = null;
    C.shopLabel = null;
    C.creditsBtn = null;
    C.creditsLabel = null;
    C.tokenIcon = null;
    C.tokenText = null;
    C.ownerStatusText = null;
    C.ownerStatsText = null;
    C.ownerLogText = null;
    C.filterBtn = null;
    C.busy = false;
    FlxG.mouse.visible = !FlxG.onMobile; // no cursor on phones
    addBg();
    if (C.screenName == "menu") buildMenu();
    else if (C.screenName == "search") M_Screens3.buildSearch();
    else if (C.screenName == "results") M_Stickers.buildResults();
    else if (C.screenName == "pick") M_Songs.buildPick();
    else if (C.screenName == "wait") M_Songs.buildWait();
    else if (C.screenName == "private") M_Lobbies.buildPrivate();
    else if (C.screenName == "lobbies") M_Lobbies.buildLobbies();
    else if (C.screenName == "lobby") M_Lobbies.buildLobby();
    else if (C.screenName == "friends") M_Spectate.buildFriends();
    else if (C.screenName == "mode") M_Chat.buildMode();
    else if (C.screenName == "chat") M_Chat.buildChat();
    else if (C.screenName == "ranks") M_Spectate.buildRanks();
    else if (C.screenName == "shop") M_Screens2.buildShop();
    else if (C.screenName == "credits") M_Screens2.buildCredits();
    else if (C.screenName == "charpick") M_Screens2.buildCharPick();
    else if (C.screenName == "spec") M_Spectate.buildSpec();
    else if (C.screenName == "profile") M_Colors.buildProfile();
    else if (C.screenName == "owner") M_Owner.buildOwner();
    else if (C.screenName == "oserver") M_Colors.buildOServer();
  }

  public function updateScreen(elapsed:Float):Void
  @:privateAccess
  {
    M_Spectate.updateAnnouncement(elapsed);
    if (C.busy) return;
    if (C.inviteOpen)
    {
      M_Spectate.updateInvite();
      return;
    }
    if (C.screenName == "menu") M_Screens2.updateMenu(elapsed);
    else if (C.screenName == "search") M_Screens3.updateSearch(elapsed);
    else if (C.screenName == "results") M_Stickers.updateResults(elapsed);
    else if (C.screenName == "wait" || C.screenName == "pick") M_Songs.updateWait(elapsed);
    else if (C.screenName == "private") M_Lobbies.updatePrivate(elapsed);
    else if (C.screenName == "lobbies") M_Lobbies.updateLobbies(elapsed);
    else if (C.screenName == "lobby") M_Lobbies.updateLobby(elapsed);
    else if (C.screenName == "friends") M_Spectate.updateFriends(elapsed);
    else if (C.screenName == "mode") M_Chat.updateMode(elapsed);
    else if (C.screenName == "chat") M_Chat.updateChat(elapsed);
    else if (C.screenName == "ranks") M_Spectate.updateRanks(elapsed);
    else if (C.screenName == "shop") M_Screens2.updateShop(elapsed);
    else if (C.screenName == "credits") M_Screens2.updateCredits(elapsed);
    else if (C.screenName == "charpick") M_Screens2.updateCharPick(elapsed);
    else if (C.screenName == "spec") M_Spectate.updateSpec(elapsed);
    else if (C.screenName == "profile") M_Colors.updateProfile(elapsed);
    else if (C.screenName == "owner") M_Owner.updateOwner(elapsed);
    else if (C.screenName == "oserver") M_Colors.updateOServer(elapsed);
  }

  public function layoutShift():Float
  @:privateAccess
  {
    var base:Float = 1280;
    try
    {
      base = FlxG.initialWidth;
    }
    catch (e:Dynamic) {}
    var d:Float = (FlxG.width - base) / 2;
    return d > 0 ? Math.round(d) : 0;
  }

  /** art that was already drawn at game size (play, rooms, globalchat, leaderboards, screen, ...) */
  /**
   * Loads an image into a sprite without ever crashing. A missing or broken image used to throw a
   * Null Object Reference and take the whole screen down with it (applyBg / putFrame / buildProfile).
   * Returns false if it didn't load; the caller then draws a stand-in.
   */
  public function safeLoad(spr:Dynamic, key:String):Bool
  @:privateAccess
  {
    try
    {
      var path = Paths.image(key);
      if (path == null || !Assets.exists(path))
      {
        trace("FNFOnline: missing image " + key);
        return false;
      }
      spr.loadGraphic(path);
      return spr.graphic != null && spr.frameWidth > 0;
    }
    catch (e:Dynamic)
    {
      trace("FNFOnline: image " + key + " failed: " + e);
    }
    return false;
  }

  public function homeImg(key:String, x:Float, y:Float):Dynamic
  @:privateAccess
  {
    var spr = new FlxSprite(x, y);
    if (!safeLoad(spr, "online/home/" + key)) spr.makeGraphic(8, 8, 0x00000000);
    spr.antialiasing = true;
    C.onlineState.add(spr);
    return spr;
  }

  /** the newer art (friends circle, arrow box, wires) was drawn at the concept picture's size (2392x1080),
   *  the game is 1.5x smaller than that, so it has to be shrunk to 2/3 */
  public function homeImgPx(key:String, x:Float, y:Float):Dynamic
  @:privateAccess
  {
    var spr = homeImg(key, x, y);
    spr.setGraphicSize(Std.int(Math.round(spr.width * 2 / 3)));
    spr.updateHitbox();
    spr.x = x;
    spr.y = y;
    return spr;
  }

  public function homeLabel(text:String, centerX:Float, y:Float):Dynamic
  @:privateAccess
  {
    var t = new FlxText(0, y, 0, text, 32);
    t.setFormat(digitFont(), 32, 0xFFFFFFFF, "center", FlxTextBorderStyle.OUTLINE, 0xFF000000);
    t.borderSize = 3;
    t.x = centerX - t.width / 2;
    C.onlineState.add(t);
    return t;
  }

  public function firstFont(paths:Array<String>):String
  @:privateAccess
  {
    for (f in paths)
    {
      try
      {
        if (Assets.exists(f)) return f;
      }
      catch (e:Dynamic) {}
    }
    return digitFont();
  }

  public function bigFont():String
  @:privateAccess
  {
    if (C.bigFontPath == null) (C.bigFontPath = firstFont(["assets/ui/fonts/YoureGone-Regular.otf", "assets/fonts/YoureGone-Regular.otf"]));
    return C.bigFontPath;
  }

  public function lcdFont():String
  @:privateAccess
  {
    if (C.lcdFontPath == null) (C.lcdFontPath = firstFont(["assets/ui/fonts/LCDMono2 Normal.ttf", "assets/fonts/LCDMono2 Normal.ttf", "assets/fonts/LCDMono2-Normal.ttf"]));
    return C.lcdFontPath;
  }

  /** the digital clock font (DS-DIGIT) */
  public function digitFont():String
  @:privateAccess
  {
    try
    {
      return Paths.font("dsdigit.ttf");
    }
    catch (e:Dynamic) {}
    return Paths.font("vcr.ttf");
  }

  /** "LOGGED IN AS NAME": bottom row, between the LOGOUT button (bottom left, like the concept)
   *  and the back button. the text shrinks if the name is long so it never runs into them */
  public function placeUserRow():Void
  @:privateAccess
  {
    if (C.userText == null || C.loginBtn == null || !M_Network.isLoggedIn()) return;
    var left:Float = C.loginBtn.x + C.loginBtn.width + 24;
    var avail:Float = FlxG.width - 250 - left;
    var size:Int = 50;
    cast(C.userText, FlxText).size = size;
    while (C.userText.width > avail && size > 20)
    {
      size -= 2;
      cast(C.userText, FlxText).size = size;
    }
    C.userText.x = left + (avail - C.userText.width) / 2;
    C.userText.y = C.loginBtn.y + (C.loginBtn.height - C.userText.height) / 2;
  }

  /** remembers the sprite (+ its normal scale: the discord logo, login button, 2/3 art etc are not at 1.0).
   *  has to be called before the sprites scale is changed the first time */
  public function remember(spr:Dynamic):Void
  @:privateAccess
  {
    if (spr != null && C.homeAnimSprites.indexOf(spr) < 0)
    {
      C.homeAnimSprites.push(spr);
      C.homeBase.push(spr.scale.x);
    }
  }

  public function baseOf(spr:Dynamic):Float
  @:privateAccess
  {
    remember(spr);
    return C.homeBase[C.homeAnimSprites.indexOf(spr)];
  }

  /** scale = normal scale * mult, right now */
  public function setMul(spr:Dynamic, mult:Float):Void
  @:privateAccess
  {
    var b:Float = baseOf(spr);
    spr.scale.set(b * mult, b * mult);
  }

  public function tw(spr:Dynamic, vals:Dynamic, dur:Float, ease:Dynamic, ?delay:Float):Void
  @:privateAccess
  {
    if (spr == null) return;
    remember(spr);
    FlxTween.tween(spr, vals, dur, {ease: ease, startDelay: delay == null ? 0 : delay});
  }

  /** tween the scale to normal scale * mult */
  public function twScale(spr:Dynamic, mult:Float, dur:Float, ease:Dynamic, ?delay:Float):Void
  @:privateAccess
  {
    if (spr == null) return;
    var to:Float = baseOf(spr) * mult;
    try
    {
      FlxTween.cancelTweensOf(spr.scale);
    }
    catch (e:Dynamic) {}
    FlxTween.tween(spr.scale, {x: to, y: to}, dur, {ease: ease, startDelay: delay == null ? 0 : delay});
  }

  public function killHomeTweens():Void
  @:privateAccess
  {
    C.homeAlive = false;
    for (sp in C.homeAnimSprites)
    {
      try
      {
        FlxTween.cancelTweensOf(sp);
      }
      catch (e:Dynamic) {}
      try
      {
        FlxTween.cancelTweensOf(sp.scale);
      }
      catch (e:Dynamic) {}
    }
    C.homeAnimSprites = [];
    C.homeBase = [];
  }

  /** starts hidden + small, then pops in with a little overshoot */
  public function popIn(spr:Dynamic, delay:Float):Void
  @:privateAccess
  {
    if (spr == null) return;
    spr.alpha = 0;
    setMul(spr, 0.2);
    tw(spr, {alpha: 1}, 0.2, FlxEase.quadOut, delay);
    twScale(spr, 1.0, 0.45, FlxEase.backOut, delay);
  }

  /** starts somewhere else (and see-through), slides to where it was placed */
  public function slideIn(spr:Dynamic, fromX:Float, fromY:Float, delay:Float, dur:Float):Void
  @:privateAccess
  {
    if (spr == null) return;
    var tx:Float = spr.x;
    var ty:Float = spr.y;
    spr.x = fromX;
    spr.y = fromY;
    spr.alpha = 0;
    tw(spr, {x: tx, y: ty}, dur, FlxEase.backOut, delay);
    tw(spr, {alpha: 1}, 0.2, FlxEase.quadOut, delay);
  }

  /** the back wires drift up and down very slowly */
  public function swayWire(spr:Dynamic, baseY:Float, amp:Float, dur:Float, up:Bool):Void
  @:privateAccess
  {
    if (!C.homeAlive || spr == null) return;
    FlxTween.tween(spr, {y: up ? baseY - amp : baseY + amp}, dur, {
      ease: FlxEase.sineInOut,
      onComplete: function(t:Dynamic) {
        if (C.homeAlive) swayWire(spr, baseY, amp, dur, !up);
      }
    });
  }

  /** wire2 = left, wire1 = top right, wire3 = bottom right (same spots as the concept) */
  public function addHomeWires():Void
  @:privateAccess
  {
    var defs:Array<Dynamic> = [
      {key: "wire2", right: false, bottom: false, dx: -90, dy: 0, amp: 7, dur: 3.2},
      {key: "wire1", right: true, bottom: false, dx: 90, dy: -50, amp: 6, dur: 2.7},
      {key: "wire3", right: true, bottom: true, dx: 90, dy: 70, amp: 8, dur: 3.6}
    ];
    for (d in defs)
    {
      try
      {
        var w = homeImgPx(d.key, 0, 0);
        var tx:Float = d.right ? FlxG.width - w.width : 0;
        var ty:Float = d.bottom ? FlxG.height - w.height : 0;
        w.x = tx + d.dx;
        w.y = ty + d.dy;
        w.alpha = 0;
        remember(w);
        var wire = w;
        var amp:Float = d.amp;
        var dur:Float = d.dur;
        FlxTween.tween(w, {x: tx, y: ty, alpha: 1}, 0.6, {
          ease: FlxEase.quartOut,
          onComplete: function(t:Dynamic) {
            swayWire(wire, ty, amp, dur, true);
          }
        });
      }
      catch (e:Dynamic)
      {
        trace("FNFOnline: wire " + d.key + " failed: " + e);
      }
    }
  }

  public function buildMenu():Void
  @:privateAccess
  {
    C.loginOpen = false;
    C.loginParts = [];
    C.menuButtons = [];
    killHomeTweens();
    C.homeAlive = true;
    C.HX = layoutShift();
    C.pressTarget = "";
    C.pressShown = false;
    C.kbNav = false;
    C.drawerOpen = false;
    C.drawerBusy = false;
    C.drawerLabels = [];

    // (the background picture was already added by addBg, tinted with the color from ur profile)

    // back wires, then the big monitor on top of them
    addHomeWires();
    C.homeScreen = homeImg("screen", 112 + C.HX, -18);

    // ur picture panel (tap = profile)
    M_Colors.addMenuFrame();

    // PLAY
    (C.playBox = homeImg("play", 386 + C.HX, 39));
    C.playPressed = homeImg("playPressed", 0, 0);
    C.playPressed.x = C.playBox.x + (C.playBox.width - C.playPressed.width) / 2;
    C.playPressed.y = C.playBox.y + (C.playBox.height - C.playPressed.height) / 2;
    C.playPressed.visible = false;
    C.menuButtons.push({parts: [C.playBox], hit: C.playBox, id: "play"});

    // SHOP (right of PLAY, "shop" under it)
    (C.shopBtn = homeImg("shopButton", 0, 0));
    C.shopBtn.setGraphicSize(196);
    C.shopBtn.updateHitbox();
    C.shopBtn.x = 918 + C.HX;
    C.shopBtn.y = 55;
    C.shopLabel = new FlxText(0, 0, 0, "SHOP", 40);
    C.shopLabel.setFormat(digitFont(), 40, 0xFFFFFFFF, "center", FlxTextBorderStyle.OUTLINE, 0xFF000000);
    C.shopLabel.borderSize = 3;
    C.shopLabel.x = C.shopBtn.x + C.shopBtn.width / 2 - C.shopLabel.width / 2;
    C.shopLabel.y = C.shopBtn.y + C.shopBtn.height - 2;
    C.onlineState.add(C.shopLabel);
    C.menuButtons.push({parts: [C.shopBtn, C.shopLabel], hit: C.shopBtn, hit2: C.shopLabel, id: "shop"});

    // CREDITS (left of PLAY, under the tokens)
    (C.creditsBtn = homeImg("credits", 0, 0));
    C.creditsBtn.setGraphicSize(172);
    C.creditsBtn.updateHitbox();
    C.creditsBtn.x = 184 + C.HX;
    C.creditsBtn.y = 77;
    C.creditsLabel = new FlxText(0, 0, 0, "CREDITS", 40);
    C.creditsLabel.setFormat(digitFont(), 40, 0xFFFFFFFF, "center", FlxTextBorderStyle.OUTLINE, 0xFF000000);
    C.creditsLabel.borderSize = 3;
    C.creditsLabel.x = C.creditsBtn.x + C.creditsBtn.width / 2 - C.creditsLabel.width / 2;
    C.creditsLabel.y = C.creditsBtn.y + C.creditsBtn.height - 2;
    C.onlineState.add(C.creditsLabel);
    C.menuButtons.push({parts: [C.creditsBtn, C.creditsLabel], hit: C.creditsBtn, hit2: C.creditsLabel, id: "credits"});

    // funk tokens (top left of the monitor)
    (C.tokenIcon = homeImg("tokens", 0, 0));
    C.tokenIcon.setGraphicSize(0, 52);
    C.tokenIcon.updateHitbox();
    C.tokenIcon.x = 198 + C.HX;
    C.tokenIcon.y = 14;
    C.tokenText = new FlxText(0, 0, 0, "" + C.myTokens, 38);
    C.tokenText.setFormat(digitFont(), 38, 0xFFFFFFFF, "left", FlxTextBorderStyle.OUTLINE, 0xFF000000);
    C.tokenText.borderSize = 3;
    C.tokenText.x = C.tokenIcon.x + C.tokenIcon.width + 8;
    C.tokenText.y = C.tokenIcon.y + C.tokenIcon.height / 2 - C.tokenText.height / 2;
    C.onlineState.add(C.tokenText);

    // the 4 icons
    // FRIENDS: the arrow tab sits behind the circle, tapping the tab slides a bar out to the right
    var cx:Float = 174 + C.HX;
    var cy:Float = 304;
    C.boxInSpr = homeImgPx("boxIn", cx + 112, cy + 31);
    C.boxOutSpr = homeImgPx("boxOut", cx + 112, 0);
    C.boxOutSpr.y = C.boxInSpr.y + (C.boxInSpr.height - C.boxOutSpr.height) / 2;
    C.boxOutSpr.visible = false;
    var fr = homeImgPx("friends", cx, cy);
    C.friendsCircle = fr;
    var frL = homeLabel("FRIENDS", cx + 103, 478);
    C.menuButtons.push({parts: [C.boxInSpr, fr, frL], hit: fr, hit2: frL, id: "friends"});
    // the words that show inside the bar: 4 on top, 3 under them (the arrow at the end of the bar stays free)
    (C.drawerOffX = []);
    C.drawerCellW = [];
    var usable:Float = C.boxOutSpr.width - 50 - 110;
    for (k in 0...C.DRAWER_WORDS.length)
    {
      var top:Bool = k < 4;
      var perRow:Int = top ? 4 : 3;
      var col:Int = top ? k : k - 4;
      var cw:Float = usable / perRow;
      C.drawerOffX.push(50 + col * cw);
      C.drawerCellW.push(cw);
      var wt = new FlxText(C.boxOutSpr.x + C.drawerOffX[k], 0, cw, C.DRAWER_WORDS[k], 31);
      wt.setFormat(digitFont(), 31, 0xFF7CFF3C, "center");
      wt.y = C.boxOutSpr.y + C.boxOutSpr.height * (top ? 0.34 : 0.68) - wt.height / 2;
      wt.alpha = 0;
      wt.visible = false;
      C.onlineState.add(wt);
      C.drawerLabels.push(wt);
    }
    // invisible tap area over the arrow (moves to the arrow of the bar when it is open)
    (C.drawerHit = new FlxSprite(cx + 141, C.boxInSpr.y));
    C.drawerHit.makeGraphic(80, Std.int(C.boxInSpr.height), 0x00000000);
    C.drawerHit.visible = false;
    C.onlineState.add(C.drawerHit);

    var gc = homeImg("globalchat", 453 + C.HX, 319);
    var gcL = homeLabel("GLOBAL CHAT", 526 + C.HX, 478);
    C.menuButtons.push({parts: [gc, gcL], hit: gc, hit2: gcL, id: "global"});
    var rm = homeImg("rooms", 693 + C.HX, 318);
    var rmL = homeLabel("ROOMS", 765 + C.HX, 478);
    C.menuButtons.push({parts: [rm, rmL], hit: rm, hit2: rmL, id: "private"});
    var lb = homeImg("leaderboards", 908 + C.HX, 310);
    var lbL = homeLabel("LEADERBOARDS", 1004 + C.HX, 478);
    C.menuButtons.push({parts: [lb, lbL], hit: lb, hit2: lbL, id: "ranks"});
    // friends label sat at the old position before the circle moved; centered under circle + tab now
    frL.x = (cx + (C.boxInSpr.x + C.boxInSpr.width)) / 2 - frL.width / 2;

    // LOGIN / LOGOUT: bottom left corner, same spot + size as the concept
    var inOut:Bool = M_Network.isLoggedIn();
    C.loginBtn = homeImg(inOut ? "logout" : "login", 0, 0);
    C.loginBtn.setGraphicSize(Std.int(Math.round(C.loginBtn.width * 0.827)));
    C.loginBtn.updateHitbox();
    C.loginBtn.x = 48;
    C.loginBtn.y = FlxG.height - C.loginBtn.height - 12;
    C.menuButtons.push({parts: [C.loginBtn], hit: C.loginBtn, id: inOut ? "logout" : "login"});


    addBackButton();
    if (C.backBtn != null)
    {
      C.backBtn.x = FlxG.width - C.backBtn.width - 20;
      C.backBtn.y = FlxG.height - C.backBtn.height - 15;
    }

    C.userText = new FlxText(0, FlxG.height - 82, 0, "", 50);
    C.userText.setFormat(bigFont(), 50, 0xFFFFFFFF, "left", FlxTextBorderStyle.OUTLINE, 0xFF000000);
    C.userText.borderSize = 3;
    C.onlineState.add(C.userText);
    if (!M_Network.isLoggedIn()) C.userText.visible = false;

    C.discordBtn = makeDiscordButton();
    C.discordBtn.x = FlxG.width - C.discordBtn.width - 14;
    C.discordBtn.y = 12;
    C.onlineState.add(C.discordBtn);

    C.noticeText = makeText(540, C.noticeMsg, 26);
    C.noticeText.color = 0xFFFF6666;
    C.onlineState.add(C.noticeText);
    C.noticeMsg = "";

    refreshUser();

    // "12 ONLINE" (top right of the monitor, left of the discord logo)
    var cntRight:Float = Math.min(1170 + C.HX, C.discordBtn.x - 12);
    C.onlineCountText = new FlxText(cntRight - 470, 14, 470, "...", 34);
    C.onlineCountText.setFormat(digitFont(), 34, 0xFF7CFF3C, "right", FlxTextBorderStyle.OUTLINE, 0xFF000000);
    C.onlineCountText.borderSize = 2;
    C.onlineState.add(C.onlineCountText);
    C.countTimer = 0;
    M_Screens2.fetchOnlineCount();

    // the file scan can hitch for a moment, so it waits until the intro animation is over
    M_Network.later(1.2, function(t:Dynamic) {
      try
      {
        M_Colors.scanBotplay();
      }
      catch (e:Dynamic) {}
    });
    if (M_Chat.getDevice() == "") M_Chat.showDevicePrompt(0);
    else M_Screens2.showNewsIfNew();

    C.menuSel = 0;
    refreshMenuSel(false);

    playHomeIntro();

    // stay connected on the menu so friend invites + announcements reach u
    if (M_Network.isLoggedIn() && !C.connected && !C.connecting) M_Network.connect();
  }

  /** everything comes in with a short stagger instead of just being there */
  public function playHomeIntro():Void
  @:privateAccess
  {
    try
    {
      if (C.homeScreen != null)
      {
        C.homeScreen.alpha = 0;
        tw(C.homeScreen, {alpha: 1}, 0.3, FlxEase.quadOut);
      }
      // picture panel slides in from the left edge
      for (p in C.homeFrameParts) slideIn(p, p.x - 150, p.y, 0.05, 0.5);
      // PLAY
      popIn(C.playBox, 0.12);
      if (C.shopBtn != null) popIn(C.shopBtn, 0.18);
      if (C.creditsBtn != null) popIn(C.creditsBtn, 0.18);
      if (C.creditsLabel != null) popIn(C.creditsLabel, 0.18);
      if (C.shopLabel != null) popIn(C.shopLabel, 0.18);
      if (C.tokenIcon != null) popIn(C.tokenIcon, 0.4);
      if (C.tokenText != null) popIn(C.tokenText, 0.4);
      // icons, one after the other
      var n:Int = 0;
      for (b in C.menuButtons)
      {
        if (b.id == "friends")
        {
          slideIn(C.boxInSpr, C.friendsCircle.x + 40, C.boxInSpr.y, 0.3, 0.45); // the tab slides out from behind the circle
          popIn(C.friendsCircle, 0.22);
          popIn(b.parts[2], 0.22);
          n++;
        }
        else if (b.id == "global" || b.id == "private" || b.id == "ranks")
        {
          for (p in (b.parts : Array<Dynamic>)) popIn(p, 0.22 + 0.07 * n);
          n++;
        }
      }
      // login/logout slides in from the left edge
      if (C.loginBtn != null) slideIn(C.loginBtn, -C.loginBtn.width, C.loginBtn.y, 0.3, 0.45);
      if (C.onlineCountText != null)
      {
        C.onlineCountText.alpha = 0;
        tw(C.onlineCountText, {alpha: 1}, 0.4, FlxEase.quadOut, 0.45);
      }
      if (C.userText != null && C.userText.visible)
      {
        C.userText.alpha = 0;
        tw(C.userText, {alpha: 1}, 0.4, FlxEase.quadOut, 0.5);
      }
      popIn(C.discordBtn, 0.5);
    }
    catch (e:Dynamic)
    {
      trace("FNFOnline: intro animation failed: " + e);
    }
  }

  // ---------- friends bar (slides out of the friends button)

  /** moves a sprite to the top of the screen's draw order (keeps its camera) */
  public function bringToFront(spr:Dynamic):Void
  @:privateAccess
  {
    if (spr == null || C.onlineState == null) return;
    try
    {
      if (C.onlineState.members.indexOf(spr) >= 0) C.onlineState.remove(spr, true);
      C.onlineState.add(spr);
    }
    catch (e:Dynamic) {}
  }

  public function openDrawerLook():Void
  @:privateAccess
  {
    C.drawerOpen = true;
    C.drawerBusy = true;
    // the bar was added before the GLOBAL CHAT / ROOMS icons, so it was drawn under them
    bringToFront(C.boxOutSpr);
    for (l in C.drawerLabels) bringToFront(l);
    bringToFront(C.drawerHit);
    var b:Float = baseOf(C.boxOutSpr);
    var startScale:Float = b * C.boxInSpr.width / C.boxOutSpr.width;
    C.boxOutSpr.visible = true;
    C.boxOutSpr.alpha = 1;
    C.boxOutSpr.origin.set(0, C.boxOutSpr.frameHeight / 2); // grows out from behind the circle (origin is in picture pixels)
    C.boxOutSpr.offset.x = 0; // keep the left edge where it is while scaling from the left
    C.boxOutSpr.scale.set(startScale, b);
    C.boxInSpr.alpha = 0;
    try
    {
      FlxTween.cancelTweensOf(C.boxOutSpr.scale);
    }
    catch (e:Dynamic) {}
    FlxTween.tween(C.boxOutSpr.scale, {x: b}, 0.34, {ease: FlxEase.backOut});
    for (k in 0...C.drawerLabels.length)
    {
      var l = C.drawerLabels[k];
      var lx:Float = C.boxOutSpr.x + C.drawerOffX[k];
      l.visible = true;
      l.alpha = 0;
      l.x = lx - 30;
      tw(l, {alpha: 1, x: lx}, 0.28, FlxEase.quadOut, 0.14 + 0.06 * k);
    }
    // tapping the arrow at the end of the bar closes it
    C.drawerHit.x = C.boxOutSpr.x + C.boxOutSpr.width - 110;
    C.drawerHit.makeGraphic(110, Std.int(C.boxOutSpr.height), 0x00000000);
    C.drawerHit.y = C.boxOutSpr.y;
    M_Network.later(0.36, function(t:Dynamic) {
      C.drawerBusy = false;
    });
  }

  public function closeDrawerLook():Void
  @:privateAccess
  {
    C.drawerBusy = true;
    for (l in C.drawerLabels) tw(l, {alpha: 0}, 0.1, FlxEase.quadIn);
    var endScale:Float = baseOf(C.boxOutSpr) * C.boxInSpr.width / C.boxOutSpr.width;
    try
    {
      FlxTween.cancelTweensOf(C.boxOutSpr.scale);
    }
    catch (e:Dynamic) {}
    FlxTween.tween(C.boxOutSpr.scale, {x: endScale}, 0.22, {
      ease: FlxEase.quadIn,
      startDelay: 0.05,
      onComplete: function(t:Dynamic) {
        C.boxOutSpr.visible = false;
        for (l in C.drawerLabels) l.visible = false;
        C.boxInSpr.alpha = 1;
        C.drawerOpen = false;
        C.drawerBusy = false;
        C.drawerHit.makeGraphic(80, Std.int(C.boxInSpr.height), 0x00000000);
        C.drawerHit.x = C.friendsCircle.x + 141;
        C.drawerHit.y = C.boxInSpr.y;
      }
    });
  }

  public function toggleDrawer():Void
  @:privateAccess
  {
    if (C.drawerBusy) return;
    uiSound("scrollMenu", 0.5);
    if (C.drawerOpen) closeDrawerLook();
    else openDrawerLook();
  }

  public function drawerAction(k:Int):Void
  @:privateAccess
  {
    if (!M_Network.isLoggedIn())
    {
      M_Screens2.openLogin(true);
      return;
    }
    if (M_Colors.botplayBlocks()) return;
    uiSound("confirmMenu", 1.0);
    C.busy = true;
    C.pendingFriendAct = C.DRAWER_IDS[k];
    C.friendView = C.pendingFriendAct == "requests" ? "requests" : "friends";
    var l = C.drawerLabels[k];
    twScale(l, 1.25, 0.2, FlxEase.quadOut);
    tw(l, {alpha: 0}, 0.2, FlxEase.quadIn, 0.05);
    M_Network.later(0.25, function(t:Dynamic) {
      M_Network.goScreen("friends");
    });
  }

  // ---------- press feedback + taps on the home screen

  /** what is under the finger / mouse right now ("" = nothing) */
  public function pointerTarget():String
  @:privateAccess
  {
    if (!TouchUtil.pressed && !TouchUtil.justPressed && !TouchUtil.justReleased) return "";
    if (tapOver(C.discordBtn)) return "discord";
    if (C.drawerOpen)
    {
      for (k in 0...C.drawerLabels.length)
      {
        if (tapOver(C.drawerLabels[k])) return "dl:" + k;
      }
      if (tapOver(C.drawerHit)) return "drawer";
    }
    else if (tapOver(C.drawerHit) && !tapOver(C.friendsCircle)) return "drawer";
    if (tapOver(C.frameSpr)) return "frame";
    // the open bar sits on top of the chat + rooms icons: their pictures can't be tapped through it
    var overBar:Bool = C.drawerOpen && tapOver(C.boxOutSpr);
    for (i in 0...C.menuButtons.length)
    {
      var b = C.menuButtons[i];
      var coveredIcon:Bool = overBar && (b.id == "global" || b.id == "private");
      if (!coveredIcon && tapOver(b.hit)) return "btn:" + i;
      if (b.hit2 != null && tapOver(b.hit2)) return "btn:" + i;
    }
    return "";
  }

  /** show / hide the "being pressed" look of a button */
  public function pressVisual(i:Int, down:Bool):Void
  @:privateAccess
  {
    var b = C.menuButtons[i];
    if (b.id == "play" && C.playPressed != null)
    {
      // the PLAY button has its own pressed picture. alpha 0 instead of invisible so taps still count
      C.playBox.alpha = down ? 0 : 1;
      C.playPressed.visible = down;
      if (down)
      {
        C.playPressed.alpha = 1;
        setMul(C.playPressed, 1.05);
        twScale(C.playPressed, 1.0, 0.12, FlxEase.quadOut);
      }
      return;
    }
    var to:Float = down ? 0.9 : ((C.kbNav && i == C.menuSel) ? 1.06 : 1.0);
    for (part in (b.parts : Array<Dynamic>)) twScale(part, to, down ? 0.07 : 0.2, down ? FlxEase.quadOut : FlxEase.backOut);
  }

  public function setPressLook(t:String, down:Bool):Void
  @:privateAccess
  {
    if (t.indexOf("btn:") == 0)
    {
      pressVisual(Std.parseInt(t.substr(4)), down);
    }
    else if (t == "frame")
    {
      for (p in C.homeFrameParts) p.color = down ? 0xFFBBBBBB : 0xFFFFFFFF;
    }
    else if (t == "drawer")
    {
      var spr = C.drawerOpen ? C.boxOutSpr : C.boxInSpr;
      spr.color = down ? 0xFFBBBBBB : 0xFFFFFFFF;
    }
    else if (t.indexOf("dl:") == 0)
    {
      twScale(C.drawerLabels[Std.parseInt(t.substr(3))], down ? 0.88 : 1.0, 0.08, FlxEase.quadOut);
    }
    else if (t == "discord")
    {
      twScale(C.discordBtn, down ? 0.88 : 1.0, 0.08, FlxEase.quadOut);
    }
  }

  public function clearPress():Void
  @:privateAccess
  {
    if (C.pressTarget != "" && C.pressShown) setPressLook(C.pressTarget, false);
    C.pressTarget = "";
    C.pressShown = false;
    C.pressCancelled = false;
  }

  public function tapTarget(t:String):Void
  @:privateAccess
  {
    if (t.indexOf("btn:") == 0)
    {
      C.menuSel = Std.parseInt(t.substr(4));
      C.kbNav = false;
      refreshMenuSel(false);
      M_Screens2.menuAccept();
    }
    else if (t == "frame")
    {
      uiSound("confirmMenu", 1.0);
      if (M_Network.isLoggedIn()) M_Network.goScreen("profile");
      else M_Screens2.openLogin(false);
    }
    else if (t == "drawer") toggleDrawer();
    else if (t.indexOf("dl:") == 0) drawerAction(Std.parseInt(t.substr(3)));
    else if (t == "discord") openDiscord();
  }

  /** phone buzz, same little taps the main menu buttons use (does nothing on pc / phones without it) */
  public function haptic(duration:Float, amp:Float):Void
  @:privateAccess
  {
    if (!FlxG.onMobile) return;
    try
    {
      var hu:Dynamic = Type.resolveClass("funkin.util.HapticUtil");
      if (hu != null) Reflect.callMethod(hu, Reflect.field(hu, "vibrate"), [0, duration, amp, 1]);
    }
    catch (e:Dynamic) {}
  }

  /** works like the main menu's mobile buttons:
   *  - touching a button shows its HOLD look straight away
   *  - letting go while still on it = pressed (counts at that moment)
   *  - sliding off = cancelled (the hold look goes away and stays away until the finger is lifted) */
  public function updatePresses():Void
  @:privateAccess
  {
    var tgt = pointerTarget();
    if (TouchUtil.justPressed)
    {
      C.pressTarget = tgt;
      C.pressShown = false;
      C.pressCancelled = false;
      if (tgt != "" && C.kbNav)
      {
        C.kbNav = false;
        refreshMenuSel(false);
      }
    }
    if (C.pressTarget == "") return;
    var over:Bool = tgt == C.pressTarget;
    if (TouchUtil.justReleased)
    {
      var pt = C.pressTarget;
      var fire = over && !C.pressCancelled;
      clearPress();
      if (fire)
      {
        haptic(0.05, 0.5);
        tapTarget(pt);
      }
      return;
    }
    if (C.pressCancelled) return;
    if (over && !C.pressShown)
    {
      C.pressShown = true;
      setPressLook(C.pressTarget, true);
      haptic(0.01, 0.5);
    }
    else if (!over)
    {
      if (C.pressShown)
      {
        C.pressShown = false;
        setPressLook(C.pressTarget, false);
        haptic(0.01, 0.2);
      }
      C.pressCancelled = true;
    }
  }

  public function refreshUser():Void
  @:privateAccess
  {
    if (C.userText == null) return;
    var n = M_Network.getName();
    C.userText.text = M_Network.isLoggedIn() ? "LOGGED IN AS " + n.toUpperCase() : "not logged in";
    C.userText.color = 0xFFFFFFFF;
    if (M_Network.isLoggedIn() && (C.amOwner || n.toLowerCase() == "owner"))
    {
      C.userText.text += "  [OWNER]";
      C.userText.color = 0xFFFFD84A;
    }
    placeUserRow();
  }

  public function refreshMenuSel(sound:Bool):Void
  @:privateAccess
  {
    if (sound) uiSound("scrollMenu", 0.4);
    for (i in 0...C.menuButtons.length)
    {
      var on = i == C.menuSel;
      // with taps / mouse nothing is dimmed (like the concept). arrow keys highlight the selected one
      var dim = C.kbNav && !on;
      for (part in (C.menuButtons[i].parts : Array<Dynamic>))
      {
        part.color = dim ? 0xFFAAAAAA : 0xFFFFFFFF;
        if (C.kbNav || Math.abs(part.scale.x - baseOf(part)) > 0.01) twScale(part, (C.kbNav && on) ? 1.06 : 1.0, 0.16, on ? FlxEase.backOut : FlxEase.quadOut);
      }
    }
  }
}
