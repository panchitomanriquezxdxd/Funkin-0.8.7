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

// STICKERS, EMOTES, LEAVING, RESULTS SCREEN
//
// setupEmotes() / showEmote() = emote button + emotes dancing over a player
// setupStickers() / showSticker() = stickers in a match
// STICKER_COOLDOWN = how long u wait between stickers/emotes
// leaveMatch() = leaving a match
// buildResults() = the screen after a match
//
// sections in here: stickers

class FNFOnlineStickers
{
  public function new() {}

  // links to the main file (C = all the shared variables) and the other parts
  public var C:FNFOnline = null;
  public var M_Chat:FNFOnlineChat = null;
  public var M_Network:FNFOnlineNetwork = null;
  public var M_Owner:FNFOnlineOwner = null;
  public var M_Profile:FNFOnlineProfile = null;
  public var M_Screens:FNFOnlineScreens = null;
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
    M_Screens3 = C.M_Screens3;
    M_Songs = C.M_Songs;
  }


  /** every sticker in the game (and mods), from the sticker packs */
  public function allStickers():Array<String>
  @:privateAccess
  {
    if (C.stickerPaths != null) return C.stickerPaths;
    var out:Array<String> = [];
    try
    {
      var reg:Dynamic = Type.resolveClass("funkin.data.stickers.StickerRegistry");
      if (reg != null)
      {
        var inst = reg.instance;
        for (id in (inst.listEntryIds() : Array<Dynamic>))
        {
          var pack = inst.fetchEntry(id);
          if (pack == null) continue;
          var list:Array<Dynamic> = pack.getStickers();
          if (list == null) continue;
          for (s in list)
          {
            var p = "" + s;
            if (out.indexOf(p) < 0) out.push(p);
          }
        }
      }
    }
    catch (e:Dynamic) {}
    if (out.length == 0)
    {
      for (s in C.STICKER_FALLBACK) out.push("transitionSwag/stickers-set-1/" + s);
      for (s in C.STICKER_FALLBACK2) out.push("transitionSwag/stickers-set-2/" + s);
    }
    C.stickerPaths = out;
    return out;
  }

  /** phones: stop the touch arrows from firing when u tap our stuff */
  public function addDeadZone(play:Dynamic, spr:Dynamic):Void
  @:privateAccess
  {
    try
    {
      if (play.hitbox != null) play.hitbox.forEachAlive(function(hint:Dynamic) {
        hint.deadZones.push(spr);
      });
    }
    catch (e:Dynamic) {}
  }

  public function emoteInfo(id:String):Dynamic
  @:privateAccess
  {
    for (e in C.SHOP_EMOTES) if (e.id == id) return e;
    return null;
  }

  /** an emote that plays its animation (looping), scaled to h tall */
  public function makeEmoteSprite(id:String, h:Float):Dynamic
  @:privateAccess
  {
    var s = new FlxSprite();
    try
    {
      var frames = Paths.getSparrowAtlas("online/emotes/" + id);
      if (frames == null) return null;
      s.frames = frames;
      s.animation.addByPrefix("e", "emote", 25, true);
      s.animation.play("e");
      var k:Float = h / s.frameHeight;
      s.scale.set(k, k);
      s.updateHitbox();
      s.antialiasing = true;
      return s;
    }
    catch (e:Dynamic) {}
    return null;
  }

  public function setupEmotes(play:Dynamic):Void
  @:privateAccess
  {
    C.emoteBtn = null;
    C.emotePanel = null;
    C.emoteItems = [];
    C.emoteOpen = false;
    C.emoteShows = [];
    C.emoteWait = 0;
    C.emoteHint = null;
    if (C.stickerCam == null || C.stickerBtn == null) return;
    try
    {
      C.emoteBtn = new FlxSprite();
      if (!M_Screens.safeLoad(C.emoteBtn, "online/emoteButton")) C.emoteBtn.makeGraphic(112, 112, 0xFF3A3D57);
      C.emoteBtn.setGraphicSize(112, 112);
      C.emoteBtn.updateHitbox();
      C.emoteBtn.antialiasing = true;
      C.emoteBtn.x = C.stickerBtn.x - C.emoteBtn.width - 14;
      C.emoteBtn.y = C.stickerBtn.y;
      C.emoteBtn.cameras = [C.stickerCam];
      play.add(C.emoteBtn);
      addDeadZone(play, C.emoteBtn);
    }
    catch (e:Dynamic)
    {
      C.emoteBtn = null;
    }
  }

  public function setEmoteMenu(open:Bool):Void
  @:privateAccess
  {
    var play = PlayState.instance;
    if (play == null || C.emoteBtn == null) return;
    C.emoteOpen = open;
    if (open && C.stickerOpen) setStickerMenu(false);
    // (re)build the list: only the emotes u own
    for (it in C.emoteItems)
    {
      try
      {
        it.spr.destroy();
      }
      catch (e:Dynamic) {}
    }
    C.emoteItems = [];
    if (C.emotePanel != null) C.emotePanel.visible = false;
    if (C.emoteHint != null) C.emoteHint.visible = false;
    if (!open)
    {
      FunkinSound.playOnce(Paths.sound("cancelMenu"), 0.5);
      return;
    }
    var owned:Array<Dynamic> = [];
    for (e in C.SHOP_EMOTES) if (C.myEmoteOwned.indexOf(e.id) >= 0) owned.push(e);
    var cell:Int = 120;
    var pw:Int = cell + 20;
    var ph:Int = Std.int(Math.max(1, owned.length) * cell + 20);
    if (C.emotePanel == null)
    {
      C.emotePanel = new FlxSprite();
      C.emotePanel.cameras = [C.stickerCam];
      play.add(C.emotePanel);
      addDeadZone(play, C.emotePanel);
    }
    C.emotePanel.makeGraphic(pw, ph, 0x00000000, true);
    FlxSpriteUtil.drawRoundRect(C.emotePanel, 0, 0, pw, ph, 24, 24, 0x88000000);
    C.emotePanel.x = C.emoteBtn.x + C.emoteBtn.width / 2 - pw / 2;
    C.emotePanel.y = C.emoteBtn.y + C.emoteBtn.height + 10;
    C.emotePanel.visible = true;
    if (owned.length == 0)
    {
      if (C.emoteHint == null)
      {
        C.emoteHint = new FlxText(0, 0, 220, "no emotes yet, get them in the SHOP", 18);
        C.emoteHint.setFormat(M_Screens.digitFont(), 18, 0xFFFFFFFF, "center", FlxTextBorderStyle.OUTLINE, 0xFF000000);
        C.emoteHint.cameras = [C.stickerCam];
        play.add(C.emoteHint);
      }
      C.emoteHint.x = C.emoteBtn.x + C.emoteBtn.width / 2 - 110;
      C.emoteHint.y = C.emoteBtn.y + C.emoteBtn.height + 16;
      C.emoteHint.visible = true;
      C.emotePanel.visible = false;
    }
    for (i in 0...owned.length)
    {
      var s:Dynamic = makeEmoteSprite(owned[i].id, cell - 16);
      if (s == null) continue;
      s.x = C.emotePanel.x + pw / 2 - s.width / 2;
      s.y = C.emotePanel.y + 10 + i * cell + (cell - s.height) / 2;
      s.cameras = [C.stickerCam];
      play.add(s);
      C.emoteItems.push({spr: s, id: owned[i].id});
    }
    FunkinSound.playOnce(Paths.sound("scrollMenu"), 0.5);
  }

  public function updateEmotes(play:Dynamic, elapsed:Float):Void
  @:privateAccess
  {
    if (C.emoteWait > 0) (C.emoteWait = C.emoteWait - (elapsed));
    // the dancing ones over the players: fade out at the end
    for (sh in C.emoteShows.copy())
    {
      sh.life -= elapsed;
      if (sh.life < 0.3) sh.spr.alpha = Math.max(0, sh.life / 0.3);
      if (sh.life <= 0)
      {
        C.emoteShows.remove(sh);
        try
        {
          play.remove(sh.spr);
          sh.spr.destroy();
        }
        catch (e:Dynamic) {}
      }
    }
    if (C.emoteBtn == null) return;
    if (C.leaveAsk)
    {
      if (C.emoteOpen) setEmoteMenu(false);
      return;
    }
    if (M_Screens.clicked(C.emoteBtn))
    {
      setEmoteMenu(!C.emoteOpen);
      return;
    }
    if (!C.emoteOpen) return;
    if (TouchUtil.justReleased)
    {
      for (it in C.emoteItems)
      {
        if (M_Screens.clicked(it.spr))
        {
          sendEmote(it.id);
          return;
        }
      }
      if (!M_Screens.tapOver(C.emotePanel)) setEmoteMenu(false);
    }
  }

  public function sendEmote(id:String):Void
  @:privateAccess
  {
    setEmoteMenu(false);
    if (C.emoteWait > 0) return;
    C.emoteWait = C.STICKER_COOLDOWN;
    showEmote(id, true);
    if (C.connected && !C.opponentLeft) M_Network.relay({type: "emote", id: id});
  }

  /** the emote dances over whoever sent it for 2 loops */
  public function showEmote(id:String, mine:Bool):Void
  @:privateAccess
  {
    var meIsBf = C.match != null && C.match.side == "bf";
    showEmoteSide(id, mine == meIsBf, mine);
  }

  /** isRight = over the bf side, key = which player (one emote each at a time) */
  public function showEmoteSide(id:String, isRight:Bool, key:Dynamic):Void
  @:privateAccess
  {
    var play = PlayState.instance;
    if (play == null || emoteInfo(id) == null) return;
    if (C.stickerCam == null)
    {
      // spectators dont have the sticker stuff, make the camera for it
      try
      {
        C.stickerCam = new FlxCamera();
        C.stickerCam.bgColor = 0x00000000;
        FlxG.cameras.add(C.stickerCam, false);
      }
      catch (e:Dynamic)
      {
        return;
      }
    }
    try
    {
      for (sh in C.emoteShows.copy())
      {
        if (sh.mine == key)
        {
          C.emoteShows.remove(sh);
          play.remove(sh.spr);
          sh.spr.destroy();
        }
      }
      var s:Dynamic = makeEmoteSprite(id, 230);
      if (s == null) return;
      var midX = isRight ? FlxG.width * 0.66 : FlxG.width * 0.24;
      s.x = midX - s.width / 2;
      s.y = FlxG.height * 0.42 - s.height / 2;
      s.cameras = [C.stickerCam];
      play.add(s);
      var sx = s.scale.x;
      s.scale.set(sx * 0.2, sx * 0.2);
      FlxTween.tween(s.scale, {x: sx, y: sx}, 0.25, {ease: FlxEase.backOut});
      C.emoteShows.push({spr: s, life: 2.4, mine: key});
    }
    catch (e:Dynamic) {}
  }

  public function setupStickers(play:Dynamic):Void
  @:privateAccess
  {
    C.stickerItems = [];
    C.stickerBubbles = [];
    C.stickerOpen = false;
    C.stickerScroll = 0;
    C.stickerWait = 0;
    C.stickerDragY = -1;
    C.stickerCam = null;
    C.stickerBtn = null;
    try
    {
      C.stickerCam = new FlxCamera();
      C.stickerCam.bgColor = 0x00000000;
      FlxG.cameras.add(C.stickerCam, false);

      C.stickerBtn = new FunkinSprite();
      if (!M_Screens.safeLoad(C.stickerBtn, "online/stickerButton")) C.stickerBtn.makeGraphic(112, 112, 0xFF3A3D57);
      C.stickerBtn.setGraphicSize(112, 112); // same size the old button had
      C.stickerBtn.updateHitbox();
      C.stickerBtn.antialiasing = true;
      // right under the pause button (phones), same corner on pc
      var cx:Float = FlxG.width - 35 - 50;
      var top:Float = 35 + 100 + 12;
      try
      {
        var pb = play.pauseButton;
        if (pb != null)
        {
          var pcx = pb.x + pb.width / 2;
          var pc = play.pauseCircle;
          var ptop = (pc != null ? pc.y + pc.height : pb.y + pb.height) + 12;
          // some versions place the pause button in a different way, only trust it if its really top right
          if (pcx > FlxG.width * 0.6 && pcx < FlxG.width && ptop > 0 && ptop < FlxG.height * 0.45)
          {
            cx = pcx;
            top = ptop;
          }
        }
      }
      catch (e:Dynamic) {}
      C.stickerBtn.x = cx - C.stickerBtn.width / 2;
      C.stickerBtn.y = top;
      if (C.stickerBtn.x + C.stickerBtn.width > FlxG.width - 6) C.stickerBtn.x = FlxG.width - 6 - C.stickerBtn.width;
      C.stickerBtn.cameras = [C.stickerCam];
      play.add(C.stickerBtn);
      addDeadZone(play, C.stickerBtn);

      // the list panel under the button, 2 columns
      (C.panelW = C.STICKER_CELL * 2 + 30);
      C.panelX = Math.min(C.stickerBtn.x + C.stickerBtn.width / 2 - C.panelW / 2, FlxG.width - C.panelW - 8);
      C.panelY = C.stickerBtn.y + C.stickerBtn.height + 10;
      C.panelH = Std.int(FlxG.height - C.panelY - 16);
      C.stickerPanel = new FunkinSprite();
      C.stickerPanel.makeGraphic(C.panelW, C.panelH, 0x00000000, true);
      FlxSpriteUtil.drawRoundRect(C.stickerPanel, 0, 0, C.panelW, C.panelH, 24, 24, 0x88000000);
      C.stickerPanel.cameras = [C.stickerCam];
      C.stickerPanel.x = C.panelX;
      C.stickerPanel.y = -9999; // off screen while closed (so it doesnt block the touch arrows)
      play.add(C.stickerPanel);
      addDeadZone(play, C.stickerPanel);

      C.stickerBar = new FlxSprite();
      C.stickerBar.makeGraphic(6, 60, 0xFFCCCCCC);
      C.stickerBar.cameras = [C.stickerCam];
      C.stickerBar.visible = false;
      play.add(C.stickerBar);

      // up/down arrows at the top + bottom of the panel (tap to scroll, works on every phone)
      (C.listX = C.panelX + 4);
      C.listY = C.panelY + 48;
      C.listH = C.panelH - 96;
      C.stickerUp = M_Screens.makeArrow("up", 0.6);
      C.stickerUp.cameras = [C.stickerCam];
      C.stickerUp.visible = false;
      play.add(C.stickerUp);
      C.stickerDown = M_Screens.makeArrow("down", 0.6);
      C.stickerDown.cameras = [C.stickerCam];
      C.stickerDown.visible = false;
      play.add(C.stickerDown);
    }
    catch (e:Dynamic)
    {
      trace("FNFOnline: stickers broke: " + e);
      C.stickerBtn = null;
    }
  }

  /** first time the menu opens: load every sticker into the grid */
  public function buildStickerList(play:Dynamic):Void
  @:privateAccess
  {
    if (C.stickerItems.length > 0) return;
    var paths = allStickers();
    var i = 0;
    for (p in paths)
    {
      var spr = new FunkinSprite();
      try
      {
        spr.loadTexture(p);
      }
      catch (e:Dynamic) {}
      if (spr.graphic == null)
      {
        spr.destroy();
        continue;
      }
      var fw:Float = spr.frameWidth;
      var fh:Float = spr.frameHeight;
      var fit = (C.STICKER_CELL - 8) / Math.max(fw, fh);
      centerScaled(spr, fit);
      spr.antialiasing = true;
      var col = i % 2;
      var row = Std.int(i / 2);
      spr.cameras = [C.stickerCam];
      spr.visible = false;
      play.add(spr);
      // invisible square over the cell, this is what gets tapped
      var hit = new FlxSprite();
      hit.makeGraphic(C.STICKER_CELL, C.STICKER_CELL, 0x00000000);
      hit.cameras = [C.stickerCam];
      hit.visible = false;
      play.add(hit);
      // cell center inside the list + the size it really shows at
      C.stickerItems.push({
        hit: hit,
        spr: spr,
        path: p,
        cx: 4 + col * C.STICKER_CELL + C.STICKER_CELL / 2,
        cy: row * C.STICKER_CELL + C.STICKER_CELL / 2,
        w: fw * fit,
        h: fh * fit
      });
      i++;
    }
    var rows = Std.int((C.stickerItems.length + 1) / 2);
    C.stickerMaxScroll = Math.max(0, rows * C.STICKER_CELL - C.listH);
  }

  /** puts the grid where the scroll says, only shows the ones inside the panel */
  public function layoutStickers():Void
  @:privateAccess
  {
    for (it in C.stickerItems)
    {
      var cx = C.listX + it.cx;
      var cy = C.listY + it.cy - C.stickerScroll;
      placeCentered(it.spr, cx, cy);
      it.spr.visible = C.stickerOpen && cy - it.h / 2 >= C.listY - 4 && cy + it.h / 2 <= C.listY + C.listH + 4;
      it.hit.x = cx - C.STICKER_CELL / 2;
      it.hit.y = cy - C.STICKER_CELL / 2;
      it.hit.visible = it.spr.visible;
    }
  }

  /** scale a sprite around its middle with no hitbox tricks (some game versions offset updateHitbox) */
  public function centerScaled(spr:Dynamic, fit:Float):Void
  @:privateAccess
  {
    spr.scale.set(fit, fit);
    spr.offset.set(0, 0);
    spr.origin.set(spr.frameWidth / 2, spr.frameHeight / 2);
  }

  /** puts the middle of the picture at cx, cy (works at any scale) */
  public function placeCentered(spr:Dynamic, cx:Float, cy:Float):Void
  @:privateAccess
  {
    spr.x = cx - spr.frameWidth / 2;
    spr.y = cy - spr.frameHeight / 2;
  }

  public function setStickerMenu(open:Bool):Void
  @:privateAccess
  {
    var play = PlayState.instance;
    if (play == null || C.stickerBtn == null) return;
    C.stickerOpen = open;
    if (open) buildStickerList(play);
    C.stickerPanel.y = open ? C.panelY : -9999;
    C.stickerBar.visible = open && C.stickerMaxScroll > 0;
    if (C.stickerUp != null)
    {
      C.stickerUp.x = C.panelX + (C.panelW - C.stickerUp.width) / 2;
      C.stickerUp.y = C.panelY + 4;
      C.stickerDown.x = C.stickerUp.x;
      C.stickerDown.y = C.panelY + C.panelH - C.stickerDown.height - 4;
      C.stickerUp.visible = open && C.stickerMaxScroll > 0;
      C.stickerDown.visible = open && C.stickerMaxScroll > 0;
    }
    layoutStickers();
    C.stickerDragY = -1;
    FunkinSound.playOnce(Paths.sound(open ? "scrollMenu" : "cancelMenu"), 0.5);
  }

  public function touchY():Float
  @:privateAccess
  {
    try
    {
      if (TouchUtil.touch != null)
      {
        var p = TouchUtil.touch.getScreenPosition(C.stickerCam);
        if (p != null) return p.y;
      }
    }
    catch (e:Dynamic) {}
    try
    {
      if (TouchUtil.touch != null) return TouchUtil.touch.screenY;
    }
    catch (e:Dynamic) {}
    try
    {
      var t = FlxG.touches.getFirst();
      if (t != null) return t.screenY;
    }
    catch (e:Dynamic) {}
    return -1;
  }

  public function updateStickers(play:Dynamic, elapsed:Float):Void
  @:privateAccess
  {
    if (C.stickerWait > 0) (C.stickerWait = C.stickerWait - (elapsed));
    updateBubbles(elapsed);
    if (C.stickerBtn == null) return;
    if (!FlxG.onMobile) FlxG.mouse.visible = true; // pc: click the sticker button

    if (C.leaveAsk)
    {
      if (C.stickerOpen) setStickerMenu(false);
      return;
    }
    if (M_Screens.clicked(C.stickerBtn) || FlxG.keys.anyJustPressed([9])) // TAB
    {
      setStickerMenu(!C.stickerOpen);
      return;
    }
    if (!C.stickerOpen) return;

    // scrolling: arrows (tap or hold), drag on phones, wheel on pc
    if (C.stickerUp != null && C.stickerUp.visible)
    {
      M_Screens.tickArrow(C.stickerUp);
      M_Screens.tickArrow(C.stickerDown);
      if (M_Screens.clicked(C.stickerUp)) (C.stickerScroll = C.stickerScroll - (C.STICKER_CELL * 2));
      else if (M_Screens.clicked(C.stickerDown)) (C.stickerScroll = C.stickerScroll + (C.STICKER_CELL * 2));
      else if (TouchUtil.pressed && M_Screens.tapOver(C.stickerUp)) (C.stickerScroll = C.stickerScroll - (500 * elapsed));
      else if (TouchUtil.pressed && M_Screens.tapOver(C.stickerDown)) (C.stickerScroll = C.stickerScroll + (500 * elapsed));
      C.stickerUp.alpha = C.stickerScroll > 0 ? 1 : 0.35;
      C.stickerDown.alpha = C.stickerScroll < C.stickerMaxScroll ? 1 : 0.35;
    }
    var overPanel = M_Screens.tapOver(C.stickerPanel);
    if (FlxG.mouse.wheel != 0 && overPanel) (C.stickerScroll = C.stickerScroll - (FlxG.mouse.wheel * 60));
    var y = touchY();
    if (TouchUtil.justPressed && overPanel)
    {
      C.stickerDragY = y;
      C.stickerDragStart = C.stickerScroll;
      C.stickerDragged = false;
    }
    if (C.stickerDragY >= 0 && TouchUtil.pressed && y >= 0)
    {
      if (Math.abs(y - C.stickerDragY) > 10) (C.stickerDragged = true);
      if (C.stickerDragged) (C.stickerScroll = C.stickerDragStart - (y - C.stickerDragY));
    }
    if (C.stickerScroll < 0) (C.stickerScroll = 0);
    if (C.stickerScroll > C.stickerMaxScroll) (C.stickerScroll = C.stickerMaxScroll);
    layoutStickers();

    // scroll bar
    if (C.stickerMaxScroll > 0)
    {
      var trackH = C.listH;
      var barH = Math.max(30, trackH * C.listH / (C.listH + C.stickerMaxScroll));
      C.stickerBar.setGraphicSize(6, Std.int(barH));
      C.stickerBar.updateHitbox();
      C.stickerBar.x = C.panelX + C.panelW - 12;
      C.stickerBar.y = C.listY + (trackH - barH) * (C.stickerScroll / C.stickerMaxScroll);
    }

    if (TouchUtil.justReleased)
    {
      var wasDrag = C.stickerDragged;
      var startedHere = C.stickerDragY >= 0;
      C.stickerDragY = -1;
      C.stickerDragged = false;
      if (wasDrag) return;
      // same tap check the sticker button uses (that one works everywhere)
      for (it in C.stickerItems)
      {
        if (it.spr.visible && M_Screens.clicked(it.hit))
        {
          sendSticker(it.path);
          return;
        }
      }
      // tapped somewhere else: close the menu
      if (!overPanel && !startedHere) setStickerMenu(false);
    }
  }

  public function sendSticker(path:String):Void
  @:privateAccess
  {
    if (C.stickerWait > 0) return;
    C.stickerWait = C.STICKER_COOLDOWN;
    setStickerMenu(false);
    showSticker(path, true);
    if (C.connected && !C.opponentLeft) M_Network.relay({type: "sticker", s: path});
  }

  /** the white speech bubble with the sticker in it, over whoever sent it */
  public function showSticker(path:String, mine:Bool):Void
  @:privateAccess
  {
    var play = PlayState.instance;
    if (play == null) return;
    if (C.stickerCam == null)
    {
      // stickers didnt set up (old phone / error), still show theirs
      try
      {
        C.stickerCam = new FlxCamera();
        C.stickerCam.bgColor = 0x00000000;
        FlxG.cameras.add(C.stickerCam, false);
      }
      catch (e:Dynamic)
      {
        return;
      }
    }
    try
    {
      // one bubble per player at a time
      for (b in C.stickerBubbles.copy())
        if (b.mine == mine) killBubble(b);

      var box = new FlxSprite();
      box.loadGraphic(Paths.image("online/bubble"));
      box.antialiasing = true;
      var spr = new FunkinSprite();
      spr.loadTexture(path);
      if (spr.graphic == null)
      {
        box.destroy();
        spr.destroy();
        return;
      }
      var fit = Math.min(150 / spr.frameWidth, 125 / spr.frameHeight);
      centerScaled(spr, fit);
      spr.antialiasing = true;

      // over the singer like the mockup: left side = dad, right side = bf
      var meIsBf = C.match != null && C.match.side == "bf";
      var isRight = (mine == meIsBf);
      var midX = isRight ? FlxG.width * 0.66 : FlxG.width * 0.24;
      var bx = midX - box.width / 2;
      var by = FlxG.height * 0.16;
      if (bx < 8) bx = 8;
      if (bx > FlxG.width - box.width - 8) bx = FlxG.width - box.width - 8;
      box.x = bx;
      box.y = by;
      placeCentered(spr, bx + box.width / 2, by + 145 / 2);
      box.cameras = [C.stickerCam];
      spr.cameras = [C.stickerCam];
      play.add(box);
      play.add(spr);

      // pop in
      for (s in [box, spr])
      {
        var sx = s.scale.x;
        s.scale.set(sx * 0.2, sx * 0.2);
        FlxTween.tween(s.scale, {x: sx, y: sx}, 0.25, {ease: FlxEase.backOut});
      }
      C.stickerBubbles.push({box: box, spr: spr, life: C.STICKER_SHOW, mine: mine});
      if (!mine) M_Screens.uiSound("scrollMenu", 0.6);
    }
    catch (e:Dynamic)
    {
      trace("FNFOnline: sticker bubble broke: " + e);
    }
  }

  public function killBubble(b:Dynamic):Void
  @:privateAccess
  {
    C.stickerBubbles.remove(b);
    var play = PlayState.instance;
    for (s in ([b.box, b.spr] : Array<Dynamic>))
    {
      try
      {
        FlxTween.cancelTweensOf(s.scale);
        FlxTween.cancelTweensOf(s);
        if (play != null) play.remove(s, true);
        s.destroy();
      }
      catch (e:Dynamic) {}
    }
  }

  public function updateBubbles(elapsed:Float):Void
  @:privateAccess
  {
    for (b in C.stickerBubbles.copy())
    {
      b.life -= elapsed;
      if (b.life < 0.3)
      {
        var a = Math.max(0, b.life / 0.3);
        b.box.alpha = a;
        b.spr.alpha = a;
      }
      if (b.life <= 0) killBubble(b);
    }
  }

  /** the other player quit mid match: straight to results as the winner */
  public function forfeitWin():Void
  @:privateAccess
  {
    if (!C.inMatch || C.goingToResults) return;
    C.goingToResults = true;
    C.finalScore = M_Owner.myScore();
    C.finalMisses = M_Owner.myMisses();
    M_Network.goScreen("results");
  }

  public function leaveMatch():Void
  @:privateAccess
  {
    C.party = false;
    C.singByUs = false;
    C.extraLanes = [];
    M_Network.send({t: "leave"});
    M_Network.disconnect();
    C.matchActive = false;
    C.pick = null;
    C.installing = false;
    C.pickTimeLeft = -1;
    C.waitingForPicker = false;
    C.inMatch = false;
    C.matched = false;
    C.vsText = null;
    C.waitText = null;
  }

  // ---------- results

  public function buildResults():Void
  @:privateAccess
  {
    C.resultsShown = false;
    C.resultsWait = 0;
    C.rematchMe = false;
    C.canRematch = false;
    C.statusText = M_Screens.makeText(FlxG.height / 2 - 20, (C.suddenDead ? C.noticeMsg + "\n" : "") + "waiting for " + C.match.opponent + " to finish...", 34);
    if (C.suddenDead) (C.noticeMsg = "");
    C.onlineState.add(C.statusText);
  }

  public function showResults():Void
  @:privateAccess
  {
    C.resultsShown = true;
    var forfeit = C.opponentLeft && !C.opponentFinished;
    var noContest = C.serverDown && !C.opponentFinished && !forfeit;
    var title = "TIE";
    if (noContest) title = "NO CONTEST";
    else if (forfeit || C.finalScore > C.opponentScore) title = "YOU WIN";
    else if (C.finalScore < C.opponentScore) title = "YOU LOSE";

    FunkinSound.playOnce(Paths.sound((title == "YOU LOSE" || noContest) ? "cancelMenu" : "confirmMenu"));

    // title in a colored box (green win, red lose, gray tie)
    (C.resultsTitleBox = M_Screens.styledBox(880, 104, 0xFFFFFFFF, 8));
    C.resultsTitleBox.screenCenter(FlxAxes.X);
    C.resultsTitleBox.y = 16;
    C.onlineState.add(C.resultsTitleBox);
    var big = M_Screens.bigText(0, 0, title);
    C.onlineState.add(big);
    C.resultsTitle = big;
    colorResultsTitle(title);
    addResultFrames(forfeit);
    M_Profile.addPlayedWith();

    var oppLine = forfeit ? C.match.opponent + ": left the match" : C.match.opponent + ": " + C.opponentScore + "  (" + C.opponentMisses + " misses)";
    if (noContest) oppLine = C.SERVER_DOWN;
    C.resultsBody = "you: " + C.finalScore + "  (" + C.finalMisses + " misses)\n\n" + oppLine;
    if (C.party) (C.resultsBody = M_Profile.partyResultsBody());
    // the frames show everyones score, the text under them is for rounds / rank / rematch
    (C.resultsBody = noContest ? C.SERVER_DOWN : "");
    cast(C.statusText, FlxText).size = 26;
    C.statusText.text = C.resultsBody;
    if (C.rematchOpp) C.statusText.text += (C.statusText.text != "" ? "\n\n" : "") + C.match.opponent + " wants a rematch!";
    C.statusText.y = 372;

    C.canRematch = !C.opponentLeft && !C.serverDown;
    C.rematchBox = M_Screens.styledBox(420, 96, C.COL_GREEN, 8);
    C.rematchBox.x = FlxG.width / 2 - 420 - 30;
    C.rematchBox.y = FlxG.height * 0.72;
    C.onlineState.add(C.rematchBox);
    C.rematchBtn = M_Screens.bigText(0, 0, C.party ? "AGAIN" : "REMATCH");
    C.rematchBtn.x = C.rematchBox.x + (C.rematchBox.width - C.rematchBtn.width) / 2;
    C.rematchBtn.y = C.rematchBox.y + (C.rematchBox.height - C.rematchBtn.height) / 2;
    C.rematchBtn.alpha = C.canRematch ? 1.0 : 0.3;
    C.rematchBox.alpha = C.rematchBtn.alpha;
    C.onlineState.add(C.rematchBtn);
    C.leaveBox = M_Screens.styledBox(320, 96, C.COL_RED, 8);
    C.leaveBox.x = FlxG.width / 2 + 30;
    C.leaveBox.y = C.rematchBox.y;
    C.onlineState.add(C.leaveBox);
    C.leaveBtn = M_Screens.bigText(0, 0, "LEAVE");
    C.leaveBtn.x = C.leaveBox.x + (C.leaveBox.width - C.leaveBtn.width) / 2;
    C.leaveBtn.y = C.leaveBox.y + (C.leaveBox.height - C.leaveBtn.height) / 2;
    C.onlineState.add(C.leaveBtn);
    if (forfeit && C.rankLine != "") C.statusText.text = C.resultsBody + "\n\n" + C.rankLine;
    if (C.lastRound != null) M_Chat.applyRound();
  }

  public function colorResultsTitle(title:String):Void
  @:privateAccess
  {
    if (C.resultsTitle == null || C.resultsTitleBox == null) return;
    var c = C.COL_GRAY;
    if (title.indexOf("WIN") >= 0 || title.indexOf("WON") >= 0) c = C.COL_GREEN;
    else if (title.indexOf("LOSE") >= 0 || title.indexOf("LOST") >= 0) c = C.COL_RED;
    else if (title.indexOf("TIE") >= 0) c = C.COL_ORANGE;
    C.resultsTitleBox.color = c;
    C.resultsTitle.x = C.resultsTitleBox.x + (C.resultsTitleBox.width - C.resultsTitle.width) / 2;
    C.resultsTitle.y = C.resultsTitleBox.y + (C.resultsTitleBox.height - C.resultsTitle.height) / 2;
  }

  /** everyone in a frame with their score under it, best first */
  public function addResultFrames(forfeit:Bool):Void
  @:privateAccess
  {
    C.resultFrames = [];
    var rows:Array<Dynamic> = [];
    if (C.party)
    {
      var profs:Array<Dynamic> = null;
      for (i in 0...C.partyN)
      {
        var me = i == C.mySlot;
        rows.push({
          name: me ? "you" : C.partyNames[i],
          pfp: me ? M_Profile.myPfp() : (C.partyPfps.length > i ? C.partyPfps[i] : "default1"),
          s: me ? C.finalScore : C.pScore[i],
          line: (C.pLeft[i] && !me) ? "left" : (me ? C.finalScore : C.pScore[i]) + " (" + (me ? C.finalMisses : C.pMiss[i]) + " misses)",
          me: me
        });
      }
      rows.sort(function(a:Dynamic, b:Dynamic) return Std.int(b.s - a.s));
    }
    else
    {
      rows.push({name: "you", pfp: M_Profile.myPfp(), s: C.finalScore, line: C.finalScore + " (" + C.finalMisses + " misses)", me: true});
      rows.push({name: "" + C.match.opponent, pfp: M_Screens.pfpOfProfile(C.oppProfile), s: C.opponentScore, line: forfeit ? "left the match" : C.opponentScore + " (" + C.opponentMisses + " misses)", me: false});
    }
    var size:Float = rows.length > 2 ? 120 : 140;
    var gap:Float = rows.length > 2 ? 110 : 220;
    var totalW = rows.length * size + (rows.length - 1) * gap;
    var fx = (FlxG.width - totalW) / 2;
    for (i in 0...rows.length)
    {
      var r = rows[i];
      var parts = M_Screens.pfpCard(fx + i * (size + gap), 140, size, r.pfp, (C.party ? (i + 1) + ". " : "") + r.name, r.line);
      if (!r.me) C.resultFrames.push({spr: parts[0], name: r.name});
    }
  }

  public function startRematch():Void
  @:privateAccess
  {
    // same room, new song pick
    (C.lastRound = null);
    if (C.party) for (i in 0...C.partyN) C.pRematch[i] = false;
    C.nextRoundTime = -1;
    C.rematchMe = false;
    C.rematchOpp = false;
    C.inMatch = false;
    C.goingToResults = false;
    C.pick = null;
    C.matched = true;
    M_Screens.uiSound("confirmMenu", 1.0);
    if (C.match.side == "bf") M_Songs.goPick();
    else
    {
      C.waitText0 = C.match.opponent + " is picking a song...";
      M_Network.goScreen("wait");
    }
  }


  public function updateResults(elapsed:Float):Void
  @:privateAccess
  {
    if (C.loginOpen)
    {
      M_Screens3.updateLogin(elapsed);
      return;
    }
    if (M_Profile.updateCard()) return;
    if (C.resultsShown && C.match != null)
    {
      for (f in C.resultFrames)
      {
        if (M_Screens.clicked(f.spr))
        {
          M_Screens.uiSound("scrollMenu", 1.0);
          M_Profile.openCard(f.name);
          return;
        }
      }
      for (t in C.playedNames)
      {
        if (M_Screens.clicked(t))
        {
          M_Screens.uiSound("scrollMenu", 1.0);
          M_Profile.openCard(t.text);
          return;
        }
      }
    }
    if (!C.resultsShown)
    {
      C.resultsWait = C.resultsWait + (elapsed);
      if (C.opponentFinished || C.opponentLeft || C.serverDown || C.resultsWait > 30) showResults();
      else if (M_Screens.keyBack())
      {
        leaveMatch();
        M_Network.goScreen("menu");
      }
      return;
    }
    // best of 3: next round starts by itself
    if (C.nextRoundTime > 0)
    {
      if (C.opponentLeft || C.serverDown)
      {
        C.nextRoundTime = -1;
        if (C.resultsTitle != null)
        {
          C.resultsTitle.text = C.opponentLeft ? "YOU WIN" : "NO CONTEST";
          C.resultsTitle.screenCenter(FlxAxes.X);
        }
      }
      else
      {
        var before = Math.ceil(C.nextRoundTime);
        C.nextRoundTime = C.nextRoundTime - (elapsed);
        if (Math.ceil(C.nextRoundTime) != before && C.statusText != null) C.statusText.text = C.resultsBody + "\nnext round in " + Math.ceil(Math.max(0, C.nextRoundTime)) + "...";
        if (C.nextRoundTime <= 0)
        {
          C.nextRoundTime = -1;
          // their pick might already be here (song starting), dont restart over it
          if (C.pick == null && !C.inMatch) startRematch();
          return;
        }
      }
    }
    if (C.canRematch && (C.opponentLeft || C.serverDown))
    {
      C.canRematch = false;
      C.rematchBtn.alpha = 0.3;
      if (C.rematchBox != null) C.rematchBox.alpha = 0.3;
      C.statusText.text = C.resultsBody + "\n\n" + (C.serverDown ? C.SERVER_DOWN : C.match.opponent + " left");
    }
    if (C.canRematch && !C.rematchMe && (M_Screens.clicked(C.rematchBtn) || M_Screens.clicked(C.rematchBox) || FlxG.keys.anyJustPressed([82, 13]))) // R, enter
    {
      C.rematchMe = true;
      M_Screens.uiSound("scrollMenu", 1.0);
      M_Network.relay({type: "rematch"});
      C.rematchBtn.alpha = 0.5;
      if (C.rematchBox != null) C.rematchBox.alpha = 0.5;
      if (C.party)
      {
        M_Profile.partyCheckRematch();
        return;
      }
      if (C.rematchOpp) startRematch();
      else C.statusText.text = C.resultsBody + "\n\nwaiting for " + C.match.opponent + " to rematch...";
      return;
    }
    if (M_Screens.keyBack() || M_Screens.clicked(C.leaveBtn) || M_Screens.clicked(C.leaveBox))
    {
      M_Screens.uiSound("cancelMenu", 1.0);
      leaveMatch();
      M_Network.goScreen("menu");
    }
  }
}
