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

// SCREENS (part 1) (more)
// small helpers every menu uses + the home screen.
//
// makeText / bigText / styledBox / plainPfp = make text, boxes, profile pics
// clicked(thing) = true when u tap/click it
// buildScreen() / updateScreen() = the list of all screens, add a new screen there
// homeImg("name", x, y) = loads a pic from images/online/home
// buildMenu() = the home screen. button spots (x/y) are in here
// digitFont() = the DS-DIGIT font
//
// sections in here: screens

class FNFOnlineScreens2
{
  public function new() {}

  // links to the main file (C = all the shared variables) and the other parts
  public var C:FNFOnline = null;
  public var M_Chat:FNFOnlineChat = null;
  public var M_Colors:FNFOnlineColors = null;
  public var M_Network:FNFOnlineNetwork = null;
  public var M_Screens:FNFOnlineScreens = null;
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
    M_Network = C.M_Network;
    M_Screens = C.M_Screens;
    M_Screens3 = C.M_Screens3;
    M_Songs = C.M_Songs;
    M_Spectate = C.M_Spectate;
    M_Stickers = C.M_Stickers;
  }


  public function menuAccept():Void
  @:privateAccess
  {
    var id = C.menuButtons[C.menuSel].id;
    if (id == "credits")
    {
      // no login needed to see who made it
      M_Screens.uiSound("confirmMenu", 1.0);
      C.busy = true;
      M_Network.later(0.2, function(t:Dynamic) M_Network.goScreen("credits"));
      return;
    }
    if (id == "login")
    {
      openLogin(false);
      return;
    }
    if (id == "logout")
    {
      // forget the login on this device and show the menu again with LOGIN
      M_Screens.uiSound("cancelMenu", 1.0);
      M_Network.disconnect();
      M_Network.setToken("");
      C.noticeMsg = "logged out";
      M_Network.goScreen("menu");
      return;
    }
    if (!M_Network.isLoggedIn())
    {
      openLogin(true);
      return;
    }
    if ((id == "play" || id == "private") && M_Colors.botplayBlocks()) return;
    C.busy = true;
    M_Screens.uiSound("confirmMenu", 1.0);
    var parts:Array<Dynamic> = [];
    for (p in (C.menuButtons[C.menuSel].parts : Array<Dynamic>)) parts.push(p);
    if (id == "play" && C.playPressed != null)
    {
      // the pressed picture is only shown while the button is held: once it's let go the normal button is back
      C.playPressed.visible = false;
      C.playBox.alpha = 1;
      M_Screens.setMul(C.playBox, 1.0);
    }
    // the chosen button grows a bit and fades out, then the next screen opens
    // (PLAY stays as it is: no zoom, no fade)
    if (id != "play")
    {
      for (part in parts)
      {
        M_Screens.twScale(part, 1.14, 0.3, FlxEase.quadIn);
        M_Screens.tw(part, {alpha: 0}, 0.22, FlxEase.quadIn, 0.1);
      }
    }
    M_Network.later(0.34, function(t:Dynamic) {
      if (id == "play") M_Network.goScreen("lobbies");
      else if (id == "private")
      {
        // ROOMS = a private lobby (not in the list, friends join with the code)
        (C.lbIntent = {create: true, priv: true});
        C.myRoomCode = null;
        C.lobbyCode = null;
        goCharPick("lobby");
      }
      else if (id == "friends") M_Network.goScreen("friends");
      else if (id == "ranks") M_Network.goScreen("ranks");
      else if (id == "shop")
      {
        C.shopKind = "char";
        M_Network.goScreen("shop");
      }
      else if (id == "owner") M_Network.goScreen("owner");
      else if (id == "global")
      {
        C.chatGlobal = true;
        C.chatWith = "GLOBAL";
        M_Network.goScreen("chat");
      }
    });
  }

  public function buildCredits():Void
  @:privateAccess
  {
    C.creditPage = 0;
    C.creditTime = 0;
    // black over everything (the monitor too), the pages are drawn on the normal camera
    var black = new FlxSprite(0, 0);
    black.makeGraphic(FlxG.width, FlxG.height, 0xFF000000);
    black.cameras = [FlxG.camera];
    black.scrollFactor.set(0, 0);
    C.onlineState.add(black);
    C.creditSpr = new FlxSprite();
    C.creditSpr.antialiasing = true;
    C.creditSpr.cameras = [FlxG.camera];
    C.onlineState.add(C.creditSpr);
    C.creditHint = new FlxText(0, FlxG.height - 48, FlxG.width, "", 30);
    C.creditHint.setFormat(M_Screens.digitFont(), 30, 0xFFFFFFFF, "center", FlxTextBorderStyle.OUTLINE, 0xFF000000);
    C.creditHint.borderSize = 2;
    C.creditHint.cameras = [FlxG.camera];
    C.onlineState.add(C.creditHint);
    M_Screens.addBackButton();
    showCreditPage(false);
  }

  public function showCreditPage(fade:Bool):Void
  @:privateAccess
  {
    if (C.creditSpr == null) return;
    if (!M_Screens.safeLoad(C.creditSpr, "online/credits/page" + (C.creditPage + 1))) C.creditSpr.makeGraphic(8, 8, 0x00000000);
    // fit the whole page on screen
    // a bit of space around it so nothing touches the screen edges (rounded corners / notches on phones)
    var k:Float = Math.min(FlxG.width * 0.94 / C.creditSpr.frameWidth, FlxG.height * 0.94 / C.creditSpr.frameHeight);
    C.creditSpr.setGraphicSize(Std.int(C.creditSpr.frameWidth * k), Std.int(C.creditSpr.frameHeight * k));
    C.creditSpr.updateHitbox();
    C.creditSpr.screenCenter();
    if (fade)
    {
      C.creditSpr.alpha = 0;
      FlxTween.tween(C.creditSpr, {alpha: 1}, 0.25);
    }
    if (C.creditHint != null) C.creditHint.text = "";
  }

  /** the pages change by themselves with the song, when it ends u go back home (back still leaves early) */
  public function updateCredits(elapsed:Float):Void
  @:privateAccess
  {
    if (M_Screens.backPressed())
    {
      M_Screens.uiSound("cancelMenu", 1.0);
      M_Network.goScreen("menu");
      return;
    }
    C.creditTime = C.creditTime + (elapsed);
    if (C.creditTime >= C.CREDITS_LEN)
    {
      M_Network.goScreen("menu");
      return;
    }
    var page:Int = Std.int(C.creditTime / (C.CREDITS_LEN / C.CREDIT_PAGES));
    if (page >= C.CREDIT_PAGES) page = C.CREDIT_PAGES - 1;
    if (page != C.creditPage)
    {
      C.creditPage = page;
      showCreditPage(true);
    }
  }

  public function setTokens(n:Dynamic):Void
  @:privateAccess
  {
    var v:Int = 0;
    try { v = Std.int(n); } catch (e:Dynamic) { v = 0; }
    C.myTokens = v; // can be negative
    try { if (C.tokenText != null && C.screenName == "menu") C.tokenText.text = "" + C.myTokens; } catch (e:Dynamic) {}
  }

  public function setEmotes(d:Dynamic):Void
  @:privateAccess
  {
    if (d == null) return;
    try
    {
      if (d.owned != null)
      {
        C.myEmoteOwned = [];
        var arr:Array<Dynamic> = d.owned;
        for (o in arr) C.myEmoteOwned.push("" + o);
      }
    }
    catch (e:Dynamic) {}
    if (C.screenName == "shop") refreshShopRows();
  }

  public function shopList():Array<Dynamic>
  @:privateAccess
  {
    if (C.shopKind == "emote") return C.SHOP_EMOTES;
    return C.shopKind == "load" ? C.SHOP_LOADS : C.SHOP_CHARS;
  }

  public function shopItem(id:String):Dynamic
  @:privateAccess
  {
    for (c in shopList()) if (c.id == id) return c;
    return null;
  }

  public function shopOwns(id:String):Bool
  @:privateAccess
  {
    if (C.shopKind == "emote") return C.myEmoteOwned.indexOf(id) >= 0;
    if (C.shopKind == "load") return id == "default" || C.myLoadOwned.indexOf(id) >= 0;
    return ownsChar(id);
  }

  public function shopEq():String
  @:privateAccess
  {
    if (C.shopKind == "emote") return "";
    return C.shopKind == "load" ? C.myLoadEq : C.myEq;
  }

  public function shopSetEq(id:String):Void
  @:privateAccess
  {
    if (C.shopKind == "load") (C.myLoadEq = id);
    else (C.myEq = id);
    saveEq();
  }

  public function setLoads(d:Dynamic):Void
  @:privateAccess
  {
    if (d == null) return;
    try
    {
      if (d.owned != null)
      {
        C.myLoadOwned = [];
        var arr:Array<Dynamic> = d.owned;
        for (o in arr) C.myLoadOwned.push("" + o);
      }
      if (d.eq != null) (C.myLoadEq = "" + d.eq);
    }
    catch (e:Dynamic) {}
    var ok = false;
    for (l in C.SHOP_LOADS) if (l.id == C.myLoadEq) ok = true;
    if (!ok || (C.myLoadEq != "default" && C.myLoadOwned.indexOf(C.myLoadEq) < 0)) (C.myLoadEq = "default");
    saveEq();
    if (C.screenName == "shop") refreshShopRows();
  }

  /** the picture of a loading screen (classic = images/online/loading, the rest = loading_<id>) */
  public function loadImageKey(id:String):String
  @:privateAccess
  {
    return (id == null || id == "default") ? "online/loading" : "online/loading_" + id;
  }

  /** small 16:9 preview of a loading screen for the shop */
  public function makeLoadThumb(id:String, cx:Float, h:Float):Dynamic
  @:privateAccess
  {
    var t = new FlxSprite();
    if (!M_Screens.safeLoad(t, loadImageKey(id))) return null;
    t.setGraphicSize(Std.int(h * 16 / 9), Std.int(h));
    t.updateHitbox();
    t.antialiasing = true;
    t.x = cx - t.width / 2;
    C.onlineState.add(t);
    C.previewInfo.push({s: t, w: t.width, h: t.height + 4, atlas: false});
    return t;
  }

  /** what i play as in a match: "normal" or a character id */
  public function matchChar():String
  @:privateAccess
  {
    if (C.pickNormal) return "normal";
    return ownsChar(C.myEq) ? C.myEq : "bf";
  }

  public function charInfo(id:String):Dynamic
  @:privateAccess
  {
    for (c in C.SHOP_CHARS) if (c.id == id) return c;
    return null;
  }

  public function ownsChar(id:String):Bool
  @:privateAccess
  {
    return id == "bf" || C.myOwned.indexOf(id) >= 0;
  }

  /** the equipped character from last time (before the server answers) */
  public function loadEq():Void
  @:privateAccess
  {
    if (C.eqLoaded) return;
    C.eqLoaded = true;
    try
    {
      M_Network.getName();
      if (C.save.data.eqChar != null && charInfo("" + C.save.data.eqChar) != null) (C.myEq = "" + C.save.data.eqChar);
      if (C.save.data.pickNormal != null) (C.pickNormal = C.save.data.pickNormal == true);
      if (C.save.data.eqLoad != null) (C.myLoadEq = "" + C.save.data.eqLoad);
    }
    catch (e:Dynamic) {}
  }

  public function saveEq():Void
  @:privateAccess
  {
    try
    {
      M_Network.getName();
      C.save.data.eqChar = C.myEq;
      C.save.data.pickNormal = C.pickNormal;
      C.save.data.eqLoad = C.myLoadEq;
      C.save.flush();
    }
    catch (e:Dynamic) {}
  }

  public function setChars(d:Dynamic):Void
  @:privateAccess
  {
    if (d == null) return;
    C.eqLoaded = true;
    try
    {
      if (d.owned != null)
      {
        C.myOwned = [];
        var arr:Array<Dynamic> = d.owned;
        for (o in arr) C.myOwned.push("" + o);
      }
      if (d.eq != null) (C.myEq = "" + d.eq);
    }
    catch (e:Dynamic) {}
    if (charInfo(C.myEq) == null || !ownsChar(C.myEq)) (C.myEq = "bf");
    saveEq();
    if (C.screenName == "shop") refreshShopRows();
  }

  /** finds which asset library a picture is in (characters are spread over shared / week folders) */
  public function findImage(key:String):String
  @:privateAccess
  {
    var libs:Array<Dynamic> = [null, "shared", "week1", "week2", "week3", "week4", "week5", "week6", "week7", "weekend1", "tutorial"];
    for (lib in libs)
    {
      try
      {
        var path = lib == null ? Paths.image(key) : Paths.image(key, lib);
        if (path != null && Assets.exists(path)) return lib == null ? "" : lib;
      }
      catch (e:Dynamic) {}
    }
    return null;
  }

  /** a character that has no spritesheet frames (animate atlas): add it as it is, scaled down, looping idle */
  public function atlasPreview(c:Dynamic, cx:Float, footY:Float, maxH:Float, anim:String, isChar:Bool):Dynamic
  @:privateAccess
  {
    try
    {
      try
      {
        if (isChar) c.playAnimation(anim, true);
        else c.playAnimation(anim, true, false, true);
      }
      catch (e:Dynamic)
      {
        try
        {
          c.dance(true);
        }
        catch (e2:Dynamic) {}
      }
      var w:Float = 0;
      var h:Float = 0;
      try
      {
        c.updateHitbox();
        w = c.width;
        h = c.height;
      }
      catch (e:Dynamic) {}
      if (h < 40 || h > 3000 || w < 20)
      {
        // cant measure it, a normal character is about this big
        h = 420;
        w = 320;
      }
      var k:Float = maxH / h;
      c.scale.set(c.scale.x * k, c.scale.y * k);
      try
      {
        c.origin.set(0, 0);
      }
      catch (e:Dynamic) {}
      var dw:Float = w * k;
      c.x = cx - dw / 2;
      c.y = footY - maxH;
      C.onlineState.add(c);
      C.previewInfo.push({s: c, w: dw, h: maxH, atlas: true, anim: anim, isChar: isChar});
      return c;
    }
    catch (e:Dynamic)
    {
      C.previewErr = C.previewErr + (" atlas: " + e);
    }
    return null;
  }

  /** puts a preview with its feet at footY */
  public function placePreview(spr:Dynamic, cx:Float, footY:Float):Void
  @:privateAccess
  {
    for (e in C.previewInfo)
    {
      if (e.s == spr)
      {
        spr.x = cx - e.w / 2;
        spr.y = footY - e.h;
        return;
      }
    }
  }

  /** atlas characters dont loop by themselves: start the idle again when it ends */
  public function tickPreviews():Void
  @:privateAccess
  {
    for (e in C.previewInfo)
    {
      if (e.atlas != true || !e.s.visible) continue;
      try
      {
        if (e.s.isAnimationFinished())
        {
          if (e.isChar == true) e.s.playAnimation(e.anim, true);
          else e.s.playAnimation(e.anim, true, false, true);
        }
      }
      catch (e2:Dynamic) {}
    }
  }

  /** the lowest y (in screen coords) that still shows inside the monitor */
  public function visBottom():Float
  @:privateAccess
  {
    if (C.uiCam == null) return FlxG.height - 10;
    return (530 - C.uiOY) / C.uiZoom;
  }

  /** plain sprite that loops the characters idle. 3 ways to get it, the last one is its health icon */
  public function makePreviewChar(id:String, cx:Float, footY:Float, maxH:Float):Dynamic
  @:privateAccess
  {
    // every character shows as its health icon
    try
    {
      // the icon name is in the character file (senpai uses "senpai-pixel" etc)
      var keys:Array<String> = [];
      var pixel = false;
      try
      {
        var d:Dynamic = Json.parse(Assets.getText(Paths.json("characters/" + id)));
        if (d.healthIcon != null && d.healthIcon.id != null) keys.push("icons/icon-" + d.healthIcon.id);
        pixel = d.healthIcon != null && d.healthIcon.isPixel == true;
      }
      catch (e2:Dynamic) {}
      keys.push("icons/icon-" + id);
      keys.push("icons/icon-" + id + "-pixel");
      var key:String = null;
      var lib:String = null;
      for (k in keys)
      {
        if (lib == null)
        {
          lib = findImage(k);
          if (lib != null) key = k;
        }
      }
      if (lib == null) return null;
      if (key.indexOf("-pixel") >= 0) pixel = true;
      var path = lib == "" ? Paths.image(key) : Paths.image(key, lib);
      var ic = new FlxSprite();
      // icons are 2 squares side by side (normal + losing), the square is as big as the picture is tall
      ic.loadGraphic(path);
      var fs:Int = Std.int(ic.frameHeight);
      if (fs <= 0) fs = 150;
      ic.loadGraphic(path, true, fs, fs);
      ic.animation.add("i", [0], 0, false);
      ic.animation.play("i");
      ic.antialiasing = !pixel;
      var size:Int = Std.int(Math.min(150, maxH));
      ic.setGraphicSize(size, size);
      ic.updateHitbox();
      ic.x = cx - ic.width / 2;
      ic.y = footY - ic.height;
      C.onlineState.add(ic);
      C.previewInfo.push({s: ic, w: ic.width, h: ic.height, atlas: false});
      return ic;
    }
    catch (e:Dynamic)
    {
      trace("FNFOnline: icon of " + id + " failed: " + e);
    }
    return null;
  }

  public function pointerUiY():Dynamic
  @:privateAccess
  {
    var pt:Dynamic = null;
    try
    {
      pt = M_Screens.monitorOn() ? M_Screens.pointerWorld() : null;
    }
    catch (e:Dynamic) {}
    if (pt == null)
    {
      try
      {
        pt = {x: FlxG.mouse.screenX, y: FlxG.mouse.screenY};
      }
      catch (e:Dynamic) {}
    }
    return pt == null ? null : pt.y;
  }

  /** returns the new scroll. keys = also scroll with up/down */
  public function scrollInput(elapsed:Float, cur:Float, max:Float, keys:Bool):Float
  @:privateAccess
  {
    var v:Float = cur;
    try
    {
      if (FlxG.mouse.wheel != 0) v -= FlxG.mouse.wheel * 70;
    }
    catch (e:Dynamic) {}
    if (keys)
    {
      if (FlxG.keys.anyPressed([38, 87])) v -= 700 * elapsed;
      if (FlxG.keys.anyPressed([40, 83])) v += 700 * elapsed;
    }
    var py:Dynamic = pointerUiY();
    if (TouchUtil.justPressed && py != null)
    {
      C.dragging = true;
      C.dragLastY = py;
      C.dragMoved = 0;
    }
    else if (C.dragging && TouchUtil.pressed && py != null)
    {
      var d:Float = py - C.dragLastY;
      C.dragLastY = py;
      C.dragMoved = C.dragMoved + (Math.abs(d));
      v -= d;
    }
    if (v < 0) v = 0;
    if (v > max) v = max;
    return v;
  }

  /** true right after a finger drag ended (so letting go doesnt tap a button) */
  public function dragEnded():Bool
  @:privateAccess
  {
    if (!TouchUtil.justReleased) return false;
    C.dragging = false;
    var was = C.dragMoved > 14;
    C.dragMoved = 0;
    return was;
  }

  public function buildShop():Void
  @:privateAccess
  {
    loadEq();
    C.shopRows = [];
    C.shopConfirm = "";
    C.shopConfirmTime = 0;
    C.shopScroll = 0;
    C.dragging = false;
    C.previewInfo = [];
    var mid:Float = FlxG.width / 2;

    var list:Array<Dynamic> = shopList();
    for (i in 0...list.length)
    {
      var ch = list[i];
      var nm = new FlxText(mid - 260, 0, 0, ch.name, 44);
      nm.setFormat(M_Screens.digitFont(), 44, 0xFFFFFFFF, "left", FlxTextBorderStyle.OUTLINE, 0xFF000000);
      nm.borderSize = 3;
      while (nm.width > 360 && cast(nm, FlxText).size > 24)
        cast(nm, FlxText).size = cast(nm, FlxText).size - 2;
      C.onlineState.add(nm);
      var coin = M_Screens.homeImg("tokens", 0, 0);
      coin.setGraphicSize(0, 44);
      coin.updateHitbox();
      coin.x = mid + 120;
      var pr = new FlxText(0, 0, 0, "" + ch.price, 34);
      pr.setFormat(M_Screens.digitFont(), 34, 0xFFFFFFFF, "left", FlxTextBorderStyle.OUTLINE, 0xFF000000);
      pr.borderSize = 3;
      pr.x = coin.x + coin.width + 10;
      C.onlineState.add(pr);
      var tag = new FlxSprite();
      tag.antialiasing = true;
      C.onlineState.add(tag);
      var tt = new FlxText(0, 0, 0, "", 40);
      tt.setFormat(M_Screens.digitFont(), 40, 0xFFFFFFFF, "center", FlxTextBorderStyle.OUTLINE, 0xFF000000);
      tt.borderSize = 3;
      tt.angle = -7;
      C.onlineState.add(tt);
      C.shopRows.push({id: ch.id, i: i, nm: nm, coin: coin, pr: pr, tag: tag, txt: tt, prev: null, made: false, mid: mid});
    }
    C.shopMaxScroll = Math.max(0, C.SHOP_TOP + list.length * C.SHOP_ROW_H - visBottom());

    // 3 tabs: CHARACTERS / LOADING / EMOTES (the one ur on is white, the others grey)
    (C.shopTabChars = new FlxText(0, 8, 0, "CHARACTERS", 38));
    C.shopTabChars.setFormat(M_Screens.digitFont(), 38, 0xFFFFFFFF, "center", FlxTextBorderStyle.OUTLINE, 0xFF000000);
    C.shopTabChars.borderSize = 4;
    C.shopTabLoads = new FlxText(0, 8, 0, "LOADING", 38);
    C.shopTabLoads.setFormat(M_Screens.digitFont(), 38, 0xFFFFFFFF, "center", FlxTextBorderStyle.OUTLINE, 0xFF000000);
    C.shopTabLoads.borderSize = 4;
    C.shopTabEmotes = new FlxText(0, 8, 0, "EMOTES", 38);
    C.shopTabEmotes.setFormat(M_Screens.digitFont(), 38, 0xFFFFFFFF, "center", FlxTextBorderStyle.OUTLINE, 0xFF000000);
    C.shopTabEmotes.borderSize = 4;
    var gap:Float = 40;
    var tw2:Float = C.shopTabChars.width + gap + C.shopTabLoads.width + gap + C.shopTabEmotes.width;
    C.shopTabChars.x = mid - tw2 / 2 + 50;
    C.shopTabLoads.x = C.shopTabChars.x + C.shopTabChars.width + gap;
    C.shopTabEmotes.x = C.shopTabLoads.x + C.shopTabLoads.width + gap;
    C.shopTabChars.color = C.shopKind == "char" ? 0xFFFFFFFF : 0xFF777777;
    C.shopTabLoads.color = C.shopKind == "load" ? 0xFFFFFFFF : 0xFF777777;
    C.shopTabEmotes.color = C.shopKind == "emote" ? 0xFFFFFFFF : 0xFF777777;
    C.onlineState.add(C.shopTabChars);
    C.onlineState.add(C.shopTabLoads);
    C.onlineState.add(C.shopTabEmotes);
    var ti = M_Screens.homeImg("tokens", 0, 0);
    ti.setGraphicSize(0, 46);
    ti.updateHitbox();
    ti.x = mid - 560;
    ti.y = 14;
    C.shopTokenText = new FlxText(0, 0, 0, "" + C.myTokens, 34);
    C.shopTokenText.setFormat(M_Screens.digitFont(), 34, 0xFFFFFFFF, "left", FlxTextBorderStyle.OUTLINE, 0xFF000000);
    C.shopTokenText.borderSize = 3;
    C.shopTokenText.x = ti.x + ti.width + 8;
    C.shopTokenText.y = ti.y + ti.height / 2 - C.shopTokenText.height / 2;
    C.onlineState.add(C.shopTokenText);
    C.shopStatus = M_Screens.makeText(66, "", 22);
    C.shopStatus.color = 0xFFFFD84A;
    C.onlineState.add(C.shopStatus);

    M_Screens.addBackButton();
    refreshShopRows();
    if (M_Network.isLoggedIn() && !C.connected && !C.connecting) M_Network.connect();
  }

  /** puts every row where the scroll says (characters only load once their row shows up) */
  public function layoutShop():Void
  @:privateAccess
  {
    for (r in C.shopRows)
    {
      try
      {
        var top:Float = C.SHOP_TOP + r.i * C.SHOP_ROW_H - C.shopScroll;
        var cy:Float = top + C.SHOP_ROW_H / 2;
        var vis:Bool = top >= C.SHOP_TOP - 2 && top + C.SHOP_ROW_H <= visBottom() + 2;
        if (vis && !r.made)
        {
          r.made = true;
          if (C.shopKind == "emote")
          {
            r.prev = M_Stickers.makeEmoteSprite(r.id, C.SHOP_ROW_H - 16);
            if (r.prev != null)
            {
              C.onlineState.add(r.prev);
              C.previewInfo.push({s: r.prev, w: r.prev.width, h: r.prev.height, atlas: false});
            }
          }
          else r.prev = C.shopKind == "load" ? makeLoadThumb(r.id, r.mid - 420, C.SHOP_ROW_H - 24) : makePreviewChar(r.id, r.mid - 420, 0, C.SHOP_ROW_H - 16);
        }
        r.nm.y = cy - r.nm.height / 2;
        r.coin.y = cy - r.coin.height / 2;
        r.pr.y = cy - r.pr.height / 2;
        r.tag.x = r.mid + 360;
        r.tag.y = cy - r.tag.height / 2;
        r.txt.x = r.tag.x + r.tag.width * 0.57 - r.txt.width / 2;
        r.txt.y = r.tag.y + r.tag.height * 0.47 - r.txt.height / 2;
        if (r.prev != null) placePreview(r.prev, r.mid - 420, top + C.SHOP_ROW_H - 6);
        for (p in [r.nm, r.coin, r.pr, r.tag, r.prev]) if (p != null) p.visible = vis;
        r.txt.visible = vis && r.txt.text != "";
      }
      catch (e:Dynamic) {}
    }
  }

  /** $$ tag = not bought yet, EQUIP / EQUIPPED! on the plain tag */
  public function refreshShopRows():Void
  @:privateAccess
  {
    if (C.shopTokenText != null) C.shopTokenText.text = "" + C.myTokens;
    for (r in C.shopRows)
    {
      try
      {
        var owned = shopOwns(r.id);
        var plain = owned || C.shopConfirm == r.id;
        var tag = r.tag;
        if (!M_Screens.safeLoad(tag, plain ? "online/home/tagBlank" : "online/home/shop")) tag.makeGraphic(170, 150, 0xFF6DFC46);
        tag.setGraphicSize(130);
        tag.updateHitbox();
        var t = r.txt;
        t.text = owned ? (C.shopKind == "emote" ? "OWNED" : (shopEq() == r.id ? "EQUIPPED!" : "EQUIP")) : (C.shopConfirm == r.id ? "BUY?" : "");
        cast(t, FlxText).size = 40;
        while (t.width > tag.width * 0.62 && cast(t, FlxText).size > 16)
          cast(t, FlxText).size = cast(t, FlxText).size - 2;
      }
      catch (e:Dynamic) {}
    }
    layoutShop();
  }

  public function shopSay(text:String):Void
  @:privateAccess
  {
    if (C.shopStatus != null && C.screenName == "shop") C.shopStatus.text = text;
  }

  public function shopTap(id:String):Void
  @:privateAccess
  {
    var ch = shopItem(id);
    if (ch == null) return;
    if (shopOwns(id) && C.shopKind == "emote")
    {
      M_Screens.uiSound("scrollMenu", 0.6);
      shopSay("u have " + ch.name + "! use it in a match with the emote button");
      return;
    }
    if (shopOwns(id))
    {
      if (shopEq() == id)
      {
        M_Screens.uiSound("scrollMenu", 0.6);
        shopSay(ch.name + " is already equipped");
        return;
      }
      shopSetEq(id);
      M_Network.send({t: "shop_equip", id: id, kind: C.shopKind});
      M_Screens.uiSound("confirmMenu", 1.0);
      shopSay("equipped " + ch.name);
      refreshShopRows();
      return;
    }
    if (!C.connected)
    {
      M_Screens.uiSound("cancelMenu", 1.0);
      shopSay("not connected to the server yet, try again in a sec");
      if (M_Network.isLoggedIn() && !C.connecting) M_Network.connect();
      return;
    }
    if (C.myTokens < ch.price)
    {
      M_Screens.uiSound("cancelMenu", 1.0);
      shopSay("u need " + (ch.price - C.myTokens) + " more funk tokens for " + ch.name);
      return;
    }
    if (C.shopConfirm != id)
    {
      C.shopConfirm = id;
      C.shopConfirmTime = 3;
      M_Screens.uiSound("scrollMenu", 1.0);
      shopSay("tap again to buy " + ch.name + " for " + ch.price + " funk tokens");
      refreshShopRows();
      return;
    }
    C.shopConfirm = "";
    C.shopConfirmTime = 0;
    M_Screens.uiSound("confirmMenu", 1.0);
    M_Network.send({t: "shop_buy", id: id, kind: C.shopKind});
    shopSay("buying " + ch.name + "...");
    refreshShopRows();
  }

  public function updateShop(elapsed:Float):Void
  @:privateAccess
  {
    if (C.shopConfirmTime > 0)
    {
      C.shopConfirmTime = C.shopConfirmTime - (elapsed);
      if (C.shopConfirmTime <= 0)
      {
        C.shopConfirm = "";
        shopSay("");
        refreshShopRows();
      }
    }
    if (M_Screens.backPressed())
    {
      M_Screens.uiSound("cancelMenu", 1.0);
      M_Network.goScreen("menu");
      return;
    }
    tickPreviews();
    var ns = scrollInput(elapsed, C.shopScroll, C.shopMaxScroll, true);
    if (ns != C.shopScroll)
    {
      C.shopScroll = ns;
      layoutShop();
    }
    if (dragEnded()) return;
    if (M_Screens.clicked(C.shopTabChars) && C.shopKind != "char")
    {
      C.shopKind = "char";
      M_Screens.uiSound("scrollMenu", 1.0);
      M_Network.goScreen("shop");
      return;
    }
    if (M_Screens.clicked(C.shopTabLoads) && C.shopKind != "load")
    {
      C.shopKind = "load";
      M_Screens.uiSound("scrollMenu", 1.0);
      M_Network.goScreen("shop");
      return;
    }
    if (M_Screens.clicked(C.shopTabEmotes) && C.shopKind != "emote")
    {
      C.shopKind = "emote";
      M_Screens.uiSound("scrollMenu", 1.0);
      M_Network.goScreen("shop");
      return;
    }
    var tabMove:Int = FlxG.keys.anyJustPressed([39, 68, 69]) ? 1 : (FlxG.keys.anyJustPressed([37, 65, 81]) ? -1 : 0);
    if (tabMove != 0) // left/right: other tab
    {
      var tabs = ["char", "load", "emote"];
      C.shopKind = tabs[(tabs.indexOf(C.shopKind) + tabMove + 3) % 3];
      M_Screens.uiSound("scrollMenu", 1.0);
      M_Network.goScreen("shop");
      return;
    }
    for (r in C.shopRows)
    {
      if (M_Screens.clicked(r.tag) || M_Screens.clicked(r.txt))
      {
        shopTap(r.id);
        return;
      }
    }
  }

  public function goCharPick(next:String):Void
  @:privateAccess
  {
    C.charNext = next;
    M_Network.goScreen("charpick");
  }

  public function buildCharPick():Void
  @:privateAccess
  {
    loadEq();
    C.charCards = [];
    C.charList = [];
    C.pickScroll = 0;
    C.dragging = false;
    C.previewInfo = [];
    C.charList.push({id: "normal", name: "NORMAL", price: 0});
    for (ch in C.SHOP_CHARS) if (ownsChar(ch.id)) C.charList.push(ch);
    var n:Int = C.charList.length;
    C.charSel = 0;
    for (i in 0...n)
    {
      var ch = C.charList[i];
      if (ch.id == matchChar()) (C.charSel = i);
      var box = M_Screens.styledBox(Std.int(C.PICK_W - 20), Std.int(C.PICK_H - 20), 0xFF1B1D2B, 6);
      C.onlineState.add(box);
      var nm = new FlxText(0, 0, 0, ch.name, 30);
      nm.setFormat(M_Screens.digitFont(), 30, 0xFFFFFFFF, "center", FlxTextBorderStyle.OUTLINE, 0xFF000000);
      nm.borderSize = 3;
      while (nm.width > C.PICK_W - 36 && cast(nm, FlxText).size > 16)
        cast(nm, FlxText).size = cast(nm, FlxText).size - 2;
      C.onlineState.add(nm);
      C.charCards.push({id: ch.id, i: i, box: box, name: nm, prev: null, made: false});
    }
    var rows:Int = Std.int(Math.ceil(n / C.PICK_COLS));
    C.pickMaxScroll = Math.max(0, C.PICK_TOP + rows * C.PICK_H - visBottom());

    var title = new FlxText(0, 8, 0, "PICK UR CHARACTER", 52);
    title.setFormat(M_Screens.digitFont(), 52, 0xFFFFFFFF, "center", FlxTextBorderStyle.OUTLINE, 0xFF000000);
    title.borderSize = 4;
    title.x = FlxG.width / 2 - title.width / 2;
    C.onlineState.add(title);
    var hint = M_Screens.makeText(70, "tap one to play as it. get more in the SHOP", 20);
    hint.color = 0xFFAAAAAA;
    C.onlineState.add(hint);
    M_Screens.addBackButton();
    keepPickVisible();
    layoutPick();
    refreshCharSel();
  }

  public function layoutPick():Void
  @:privateAccess
  {
    var n:Int = C.charCards.length;
    var cols:Int = n < C.PICK_COLS ? n : C.PICK_COLS;
    var startX:Float = FlxG.width / 2 - cols * C.PICK_W / 2;
    for (c in C.charCards)
    {
      try
      {
        var col:Int = Std.int(c.i % C.PICK_COLS);
        var row:Int = Std.int(c.i / C.PICK_COLS);
        var x0:Float = startX + col * C.PICK_W + 10;
        var y0:Float = C.PICK_TOP + row * C.PICK_H - C.pickScroll;
        var vis:Bool = y0 >= C.PICK_TOP - 2 && y0 + C.PICK_H - 20 <= visBottom() + 2;
        if (vis && !c.made)
        {
          c.made = true;
          c.prev = makePreviewChar(c.id, x0 + (C.PICK_W - 20) / 2, 0, 140);
        }
        c.box.x = x0;
        c.box.y = y0;
        c.name.x = x0 + (C.PICK_W - 20) / 2 - c.name.width / 2;
        c.name.y = y0 + C.PICK_H - 20 - c.name.height - 12;
        if (c.prev != null) placePreview(c.prev, x0 + (C.PICK_W - 20) / 2, y0 + 158);
        for (p in [c.box, c.name, c.prev]) if (p != null) p.visible = vis;
      }
      catch (e:Dynamic) {}
    }
  }

  /** scrolls so the selected one can be seen */
  public function keepPickVisible():Void
  @:privateAccess
  {
    var row:Int = Std.int(C.charSel / C.PICK_COLS);
    var top:Float = C.PICK_TOP + row * C.PICK_H;
    if (top - C.pickScroll < C.PICK_TOP) (C.pickScroll = top - C.PICK_TOP);
    if (top + C.PICK_H - C.pickScroll > visBottom()) (C.pickScroll = top + C.PICK_H - visBottom());
    if (C.pickScroll < 0) (C.pickScroll = 0);
    if (C.pickScroll > C.pickMaxScroll) (C.pickScroll = C.pickMaxScroll);
  }

  public function refreshCharSel():Void
  @:privateAccess
  {
    for (i in 0...C.charCards.length)
    {
      var on = i == C.charSel;
      C.charCards[i].box.color = on ? 0xFFFFFFFF : 0xFF777777;
      C.charCards[i].name.color = on ? 0xFF7CFF3C : 0xFFFFFFFF;
    }
  }

  public function chooseChar(i:Int):Void
  @:privateAccess
  {
    if (i < 0 || i >= C.charList.length) return;
    var id:String = C.charList[i].id;
    if (id == "normal")
    {
      C.pickNormal = true;
      saveEq();
    }
    else
    {
      C.pickNormal = false;
      if (id != C.myEq)
      {
        C.myEq = id;
        M_Network.send({t: "shop_equip", id: id});
      }
      saveEq();
    }
    M_Screens.uiSound("confirmMenu", 1.0);
    M_Network.goScreen(C.charNext);
  }

  public function updateCharPick(elapsed:Float):Void
  @:privateAccess
  {
    if (M_Screens.backPressed())
    {
      M_Screens.uiSound("cancelMenu", 1.0);
      M_Network.goScreen(C.charNext == "search" ? "mode" : (C.charNext == "lobby" ? "lobbies" : "menu"));
      return;
    }
    if (C.charCards.length == 0) return;
    var moved:Int = 0;
    if (FlxG.keys.anyJustPressed([37, 65])) moved = -1;
    else if (FlxG.keys.anyJustPressed([39, 68])) moved = 1;
    else if (FlxG.keys.anyJustPressed([38, 87])) moved = -C.PICK_COLS;
    else if (FlxG.keys.anyJustPressed([40, 83])) moved = C.PICK_COLS;
    if (moved != 0)
    {
      var ns:Int = C.charSel + moved;
      if (ns < 0) ns = moved == -1 ? C.charCards.length - 1 : C.charSel;
      if (ns >= C.charCards.length) ns = moved == 1 ? 0 : C.charSel;
      if (ns != C.charSel)
      {
        C.charSel = ns;
        M_Screens.uiSound("scrollMenu", 1.0);
        keepPickVisible();
        layoutPick();
        refreshCharSel();
      }
    }
    if (M_Screens.keyAccept())
    {
      chooseChar(C.charSel);
      return;
    }
    tickPreviews();
    var sc = scrollInput(elapsed, C.pickScroll, C.pickMaxScroll, false);
    if (sc != C.pickScroll)
    {
      C.pickScroll = sc;
      layoutPick();
    }
    if (dragEnded()) return;
    for (i in 0...C.charCards.length)
    {
      if (M_Screens.clicked(C.charCards[i].box) || M_Screens.clicked(C.charCards[i].name))
      {
        chooseChar(i);
        return;
      }
    }
  }

  /**
   * the picked characters go into the songs chart before it loads, so the game builds them itself
   * (right spot on the stage, right way, right animations). BOYFRIEND = keep the songs normal character
   */
  public function putPickedCharsInChart(song:Dynamic):Void
  @:privateAccess
  {
    restoreChartChars();
    if (C.party) return;
    try
    {
      var d:Dynamic = song.getDifficulty(C.pick.diff, C.pick.variation);
      if (d == null) return;
      var chars:Dynamic = d.characters;
      if (chars == null) return;
      var mine:String = matchChar();
      var sw:Bool = C.match != null && C.match.side == "dad";
      setChartChars(d, sw ? C.oppChar : mine, sw ? mine : C.oppChar);
    }
    catch (e:Dynamic)
    {
      trace("FNFOnline: couldnt put the picked characters in: " + e);
    }
  }

  /** bf side + dad side picks into a chart (null / "normal" = leave that side alone) */
  public function setChartChars(d:Dynamic, bfPick:String, dadPick:String):Void
  @:privateAccess
  {
    var chars:Dynamic = d.characters;
    if (chars == null) return;
    C.charRestore = {d: d, player: chars.player, opponent: chars.opponent};
    if (bfPick != null && bfPick != "normal" && charInfo(bfPick) != null) chars.player = bfPick;
    if (dadPick != null && dadPick != "normal" && charInfo(dadPick) != null) chars.opponent = dadPick;
  }

  /** puts the songs own characters back (so freeplay etc isnt changed) */
  public function restoreChartChars():Void
  @:privateAccess
  {
    if (C.charRestore == null) return;
    try
    {
      var chars:Dynamic = C.charRestore.d.characters;
      chars.player = C.charRestore.player;
      chars.opponent = C.charRestore.opponent;
    }
    catch (e:Dynamic) {}
    C.charRestore = null;
  }

  /** puts the picked characters on the stage. BOYFRIEND = keep the songs normal character on that side */
  public function applyPickedChars(play:Dynamic):Void
  @:privateAccess
  {
    var mine:String = matchChar();
    var bfPick:String = C.swapped ? C.oppChar : mine;
    var dadPick:String = C.swapped ? mine : C.oppChar;
    if (bfPick != null && bfPick != "normal" && charInfo(bfPick) != null) swapStageChar(play, true, bfPick);
    if (dadPick != null && dadPick != "normal" && charInfo(dadPick) != null) swapStageChar(play, false, dadPick);
  }

  public function swapStageChar(play:Dynamic, isBf:Bool, id:String):Void
  @:privateAccess
  {
    try
    {
      var stage:Dynamic = play.currentStage;
      var old:Dynamic = isBf ? stage.getBoyfriend() : stage.getDad();
      if (old == null || old.characterId == id) return;
      var parser:Dynamic = Type.resolveClass("funkin.play.character.CharacterDataParser");
      var c:Dynamic = parser.fetchCharacter(id);
      if (c == null) return;
      var ct = Type.createEnum(Type.resolveEnum("funkin.play.character.CharacterType"), isBf ? "BF" : "DAD");
      // the new one takes the old ones place (the stage puts it in the right spot + facing the right way)
      stage.addCharacter(c, ct);
      old.visible = false;
      old.active = false;
      try
      {
        stage.refresh();
      }
      catch (e:Dynamic) {}
      try
      {
        var icon:Dynamic = isBf ? play.iconP1 : play.iconP2;
        if (icon != null) icon.characterId = id;
      }
      catch (e:Dynamic) {}
    }
    catch (e:Dynamic)
    {
      trace("FNFOnline: couldnt put " + id + " on the stage: " + e);
    }
  }

  public function fetchOnlineCount():Void
  @:privateAccess
  {
    if (C.countBusy) return;
    C.countBusy = true;
    var gen = C.netGen;
    M_Songs.getJson(M_Network.serverUrl("/online"), function(res:Dynamic) {
      C.countBusy = false;
      if (C.onlineCountText == null || C.screenName != "menu") return;
      var n:Int = res.online == null ? 0 : Std.int(res.online);
      if (n < 0) n = 0;
      C.onlineCountText.text = "* " + n + " ONLINE";
      C.onlineCountText.color = n > 0 ? 0xFF7CFF3C : 0xFFAAAAAA;
      if (res.maintenance == true)
      {
        C.onlineCountText.text = "SERVER UNDER MAINTENANCE, BE BACK SOON!";
        C.onlineCountText.color = 0xFFFF7777;
      }
      if (res.announce != null) M_Spectate.showAnnouncement("" + res.announce, "" + res.announceId);
      if (res.news != null && res.news.text != null) showServerNews("" + res.news.text, "" + res.news.id);
    }, function() {
      C.countBusy = false;
      if (C.onlineCountText == null || C.screenName != "menu") return;
      C.onlineCountText.text = "cant reach the server rn";
      C.onlineCountText.color = 0xFFFF7777;
    });
  }

  public function updateOnlineCount(elapsed:Float):Void
  @:privateAccess
  {
    if (C.onlineCountText == null) return;
    C.countTimer = C.countTimer + (elapsed);
    if (C.countTimer >= C.COUNT_EVERY)
    {
      C.countTimer = 0;
      fetchOnlineCount();
    }
  }

  public function sendPendingPass():Void
  @:privateAccess
  {
    if (C.pendingPass == null) return;
    M_Network.send(C.pendingPass);
    C.pendingPass = null;
  }

  /** no built in changelog: just reset the popup (the owner popup + warnings still use it) */
  public function showNewsIfNew():Void
  @:privateAccess
  {
    C.newsOpen = false;
    C.newsParts = [];
  }

  /** the owner can change the NEW popup from the server, everyone sees it once */
  public function showServerNews(text:String, id:String):Void
  @:privateAccess
  {
    if (C.newsOpen || C.deviceOpen || C.loginOpen || C.inviteOpen || C.screenName != "menu") return;
    M_Network.getName();
    if (C.save.data.serverNewsSeen == id) return;
    showNewsPopup(text, "srv:" + id);
  }

  public function showNewsPopup(text:String, id:String):Void
  @:privateAccess
  {
    C.newsShowingId = id;
    C.newsOpen = true;
    var dim = new FlxSprite();
    dim.makeGraphic(FlxG.width, FlxG.height, 0xAA000000);
    var box = M_Screens.makeBox(1150, 360, 40);
    box.screenCenter();
    var title = M_Screens.bigText(0, box.y + 25, "NEW");
    title.screenCenter(FlxAxes.X);
    title.color = 0xFFFFD84A;
    var body = M_Screens.makeText(box.y + 120, text, 28);
    C.newsOk = M_Screens.bigText(0, box.y + box.height - 95, "OK");
    C.newsOk.screenCenter(FlxAxes.X);
    C.newsParts = [dim, box, title, body, C.newsOk];
    for (p in C.newsParts) C.onlineState.add(p);
    M_Screens.uiSound("confirmMenu", 1.0);
  }

  public function updateNews():Void
  @:privateAccess
  {
    if (M_Screens.clicked(C.newsOk) || M_Screens.keyAccept() || M_Screens.backPressed())
    {
      C.newsOpen = false;
      for (p in C.newsParts)
      {
        C.onlineState.remove(p, true);
        p.destroy();
      }
      C.newsParts = [];
      C.newsOk = null;
      try
      {
        if (C.newsShowingId.indexOf("srv:") == 0) C.save.data.serverNewsSeen = C.newsShowingId.substr(4);
        C.save.flush();
      }
      catch (e:Dynamic) {}
      M_Screens.uiSound("scrollMenu", 1.0);
    }
  }

  public function updateMenu(elapsed:Float):Void
  @:privateAccess
  {
    updateOnlineCount(elapsed);
    if (C.deviceOpen)
    {
      M_Screens.clearPress();
      M_Chat.updateDevicePrompt();
      return;
    }
    if (C.newsOpen)
    {
      M_Screens.clearPress();
      updateNews();
      return;
    }
    if (C.loginOpen)
    {
      M_Screens.clearPress();
      M_Screens3.updateLogin(elapsed);
      return;
    }

    if (FlxG.keys.anyJustPressed([38, 87, 37, 65])) // up, w, left, a
    {
      M_Screens.clearPress();
      C.kbNav = true;
      C.menuSel = (C.menuSel + C.menuButtons.length - 1) % C.menuButtons.length;
      M_Screens.refreshMenuSel(true);
    }
    else if (FlxG.keys.anyJustPressed([40, 83, 39, 68])) // down, s, right, d
    {
      M_Screens.clearPress();
      C.kbNav = true;
      C.menuSel = (C.menuSel + 1) % C.menuButtons.length;
      M_Screens.refreshMenuSel(true);
    }
    else if (M_Screens.keyAccept())
    {
      menuAccept();
    }
    else if (M_Screens.backPressed())
    {
      M_Screens.uiSound("cancelMenu", 1.0);
      M_Network.goMainMenu();
    }
    else
    {
      // buttons show their pressed look WHILE held, and go on release (see updatePresses)
      M_Screens.updatePresses();
    }
  }

  /** trims spaces without StringTools (mod scripts cant use it) */
  public function trimStr(str:String):String
  @:privateAccess
  {
    var a = 0;
    var b = str.length;
    while (a < b && str.charCodeAt(a) <= 32) a++;
    while (b > a && str.charCodeAt(b - 1) <= 32) b--;
    return str.substring(a, b);
  }

  public function nameIsValid(n:String):Bool
  @:privateAccess
  {
    if (n == null || n.length < C.NAME_MINLEN || n.length > C.NAME_MAXLEN) return false;
    for (i in 0...n.length)
    {
      var c = n.charCodeAt(i);
      if (c < 33 || c > 126) return false; // no spaces or weird characters
    }
    return true;
  }

  public function openLogin(playAfter:Bool):Void
  @:privateAccess
  {
    openPopup("name", playAfter);
  }

  public function openPopup(mode:String, playAfter:Bool):Void
  @:privateAccess
  {
    C.popupMode = mode;
    C.loginOpen = true;
    C.loginPlayAfter = playAfter;
    C.nameInput = mode == "server" ? M_Network.getServer() : (C.EMPTY_MODES.indexOf(mode) >= 0 ? "" : (mode == "chat" ? C.chatDraft : M_Network.getName()));
    C.cursorTime = 0;
    C.hintFlash = 0;
    M_Screens.uiSound("scrollMenu", 1.0);

    var dim = new FlxSprite();
    dim.makeGraphic(FlxG.width, FlxG.height, 0xAA000000);
    C.onlineState.add(dim);

    C.loginPanel = M_Screens.makeBox(760, 400, 40);
    C.loginPanel.screenCenter();
    if (FlxG.onMobile) C.loginPanel.y = 10; // keep the name above the phone keyboard
    C.onlineState.add(C.loginPanel);

    var title = M_Screens.bigText(0, C.loginPanel.y + 30, C.popupMode == "server" ? "SERVER" : (C.popupMode == "code" ? "ROOM CODE" : "ENTER NAME"));
    C.loginTitle = title;
    C.authBusy = false;
    C.authGen = C.authGen + 1;
    if (mode == "friend") title.text = "ADD FRIEND";
    if (mode == "chat") title.text = "MESSAGE";
    if (mode == "oldpass") title.text = "OLD PASSWORD";
    if (mode == "report") title.text = "REPORT";
    if (mode == "myname") title.text = "NEW NAME";
    if (mode == "newpass") title.text = "NEW PASSWORD";
    if (mode == "search")
    {
      title.text = "SEARCH";
      C.nameInput = C.ownerSearch;
    }
    if (mode == "announce") title.text = "ANNOUNCE";
    if (mode == "dm") title.text = "MESSAGE";
    if (mode == "ban") title.text = "BAN";
    if (mode == "mute") title.text = "MUTE";
    if (mode == "badge") title.text = "BADGE";
    if (mode == "rating") title.text = "RATING";
    if (mode == "rename") title.text = "RENAME";
    if (mode == "news") title.text = "NEW POPUP";
    if (mode == "blockmod") title.text = "BLOCK MOD";
    if (mode == "timeout") title.text = "TIMEOUT";
    if (mode == "blockword") title.text = "BLOCK WORD";
    title.screenCenter(FlxAxes.X); // X
    C.onlineState.add(title);

    // the typing field (dark box)
    var field = M_Screens.styledBox(640, 70, 0xFF14172A, 5);
    field.screenCenter(FlxAxes.X);
    field.y = C.loginPanel.y + 138;
    C.onlineState.add(field);
    C.loginNameText = M_Screens.makeText(C.loginPanel.y + 150, "", 44);
    C.chatNormalFont = null;
    C.onlineState.add(C.loginNameText);

    C.loginHint = M_Screens.makeText(C.loginPanel.y + 218, "", 22);
    C.onlineState.add(C.loginHint);

    // OK in a green box
    var okBox = M_Screens.styledBox(220, 86, C.COL_GREEN, 7);
    okBox.screenCenter(FlxAxes.X);
    okBox.y = C.loginPanel.y + C.loginPanel.height - 112;
    C.onlineState.add(okBox);
    C.loginOk = M_Screens.bigText(0, 0, "OK");
    C.loginOk.x = okBox.x + (okBox.width - C.loginOk.width) / 2;
    C.loginOk.y = okBox.y + (okBox.height - C.loginOk.height) / 2;
    C.onlineState.add(C.loginOk);
    C.loginOkBox = okBox;

    C.loginParts = [dim, C.loginPanel, title, field, C.loginNameText, C.loginHint, okBox, C.loginOk];

    // real typing (symbols, shift, any keyboard layout) thru the window text events
    (C.wantSubmit = false);
    // backup: the stage key event knows the real symbol (shift+1 = !, shift+3 = #...)
    // its only used until the window text events show they work, so nothing types twice
    (C.keyChars = "");
    C.lastBackupTyped = null;
    C.kbFn = function(e:Dynamic) {
      try
      {
        if (C.textSeen) return;
        var cc:Int = cast(e, openfl.events.KeyboardEvent).charCode;
        if (C.popupMode == "chat" || C.popupMode == "blockword")
        {
          if (!M_Chat.chatCharOk(cc)) return;
        }
        else if (cc < 33 || cc > 126) return;
        C.keyChars = C.keyChars + (String.fromCharCode(cc));
      }
      catch (err:Dynamic) {}
    };
    C.kbFnOk = false;
    try
    {
      FlxG.stage.addEventListener("keyDown", C.kbFn);
      C.kbFnOk = true;
    }
    catch (e:Dynamic) {}
    C.textFn = function(text:Dynamic) {
      var first = !C.textSeen;
      C.textSeen = true;
      C.keyChars = "";
      // the backup already typed this key a frame ago, dont type it twice
      if (first && C.lastBackupTyped != null && text == C.lastBackupTyped) return;
      M_Screens3.onTyped(text);
    };
    C.keyFn = function(key:Dynamic, mod:Dynamic) {
      if (key == 13 || key == 1073741912) (C.wantSubmit = true); // return, numpad enter
      else if (key == 8 && FlxG.onMobile && !C.authBusy && C.nameInput.length > 0) (C.nameInput = C.nameInput.substr(0, C.nameInput.length - 1));
    };
    C.keyFnOk = false;
    try
    {
      FlxG.stage.window.onKeyDown.add(C.keyFn);
      C.keyFnOk = true;
    }
    catch (e:Dynamic) {}
    try
    {
      FlxG.stage.window.onTextInput.add(C.textFn);
      FlxG.stage.window.textInputEnabled = true;
      C.useTextEvents = true;
    }
    catch (e:Dynamic)
    {
      C.useTextEvents = false;
    }

    M_Screens3.refreshLogin();
  }
}
