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

// Lobbies
//
// sections in here: lobbies, rooms

class FNFOnlineLobbies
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
  public var M_Songs:FNFOnlineSongs = null;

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
    M_Songs = C.M_Songs;
  }


  public function lbDeviceName(d:Dynamic):String
  @:privateAccess
  {
    var s = d == null ? "" : ("" + d).toLowerCase();
    if (s == "iphone") return "IPHONE";
    if (s == "android") return "ANDROID";
    if (s == "pc") return "PC";
    return "?";
  }

  public function lbLangName(l:Dynamic):String
  @:privateAccess
  {
    var s = l == null ? "en" : "" + l;
    if (s == "es") return "SPANISH";
    if (s == "ru") return "RUSSIAN";
    return "ENGLISH";
  }

  public function lbModeName(m:Dynamic):String
  @:privateAccess
  {
    var s = m == null ? "" : "" + m;
    if (s == "classic") return "classic";
    if (s == "party") return "party";
    return "best of 3";
  }

  public function myLang():String
  @:privateAccess
  {
    return C.CHAT_LANGS[M_Chat.chatLangIndex()];
  }

  public function lbInfoMsg():Dynamic
  @:privateAccess
  {
    var dev = M_Chat.getDevice();
    if (dev == "") dev = FlxG.onMobile ? (M_Songs.isIOS() ? "iphone" : "android") : "pc";
    return {device: dev, lang: myLang(), mods: M_Chat.myModKeys()};
  }

  /** a box with a label on it (both count as the button) */
  public function lbBtn(x:Float, y:Float, w:Int, h:Int, label:String, color:Int, size:Int, ?dyn:Bool):Dynamic
  @:privateAccess
  {
    var b = M_Screens.styledBox(w, h, color, 4);
    b.x = x;
    b.y = y;
    var t = new FlxText(0, 0, 0, label, size);
    t.setFormat(M_Screens.digitFont(), size, 0xFFFFFFFF, "center", FlxTextBorderStyle.OUTLINE, 0xFF000000);
    t.borderSize = 2;
    t.x = x + (w - t.width) / 2;
    t.y = y + (h - t.height) / 2;
    if (dyn == true)
    {
      lbAdd(b);
      lbAdd(t);
    }
    else
    {
      C.onlineState.add(b);
      C.onlineState.add(t);
    }
    return {box: b, txt: t};
  }

  public function lbHit(b:Dynamic):Bool
  @:privateAccess
  {
    if (b == null || !b.box.visible) return false;
    return M_Screens.clicked(b.box) || M_Screens.clicked(b.txt);
  }

  public function lbText(x:Float, y:Float, text:String, size:Int, color:Int, ?w:Float):Dynamic
  @:privateAccess
  {
    var t = new FlxText(x, y, w == null ? 0 : w, text, size);
    t.setFormat(M_Screens.digitFont(), size, color, "left", FlxTextBorderStyle.OUTLINE, 0xFF000000);
    t.borderSize = 2;
    lbAdd(t);
    return t;
  }

  public function lbAdd(spr:Dynamic):Void
  @:privateAccess
  {
    C.onlineState.add(spr);
    C.lbDyn.push(spr);
  }

  public function lbClear(list:Array<Dynamic>):Void
  @:privateAccess
  {
    for (p in list)
    {
      try
      {
        C.onlineState.remove(p, true);
        p.destroy();
      }
      catch (e:Dynamic) {}
    }
  }

  // ---------- the list

  public function lbRequestList():Void
  @:privateAccess
  {
    if (!C.connected) return;
    var m = lbInfoMsg();
    m.t = "list_lobbies";
    M_Network.send(m);
  }

  public function buildLobbies():Void
  @:privateAccess
  {
    C.lbDyn = [];
    C.lbRows = [];
    C.lbFirst = 0;
    C.lbPollT = 0;
    C.loginOpen = false;
    C.loginParts = [];
    var mid:Float = FlxG.width / 2;
    var title = new FlxText(mid - 570, 8, 0, "LOBBIES", 48);
    title.setFormat(M_Screens.digitFont(), 48, 0xFFFFFFFF, "left", FlxTextBorderStyle.OUTLINE, 0xFF000000);
    title.borderSize = 3;
    C.onlineState.add(title);
    // buttons along the top: CREATE / CODE / RANKED / filter
    var x:Float = mid - 260;
    C.lbCreateBtn = lbBtn(x, 12, 170, 50, "CREATE", 0xFF3BB54A, 26);
    x += 180;
    C.lbCodeBtn = lbBtn(x, 12, 150, 50, "CODE", 0xFF3B7BD9, 26);
    x += 160;
    C.lbRankedBtn = lbBtn(x, 12, 160, 50, "RANKED", 0xFFE08A1E, 26);
    x += 170;
    C.lbFilterBtn = lbBtn(x, 12, 200, 50, C.lbOnlyMatching ? "MATCHING" : "ALL", 0xFF5A5F7A, 24);
    C.lbStatus = M_Screens.makeText(70, C.lbNote != "" ? C.lbNote : "loading lobbies...", 20);
    C.lbStatus.color = 0xFFFFD84A;
    C.onlineState.add(C.lbStatus);
    C.lbNote = "";
    M_Screens.addBackButton();
    if (!M_Network.isLoggedIn())
    {
      C.lbStatus.text = "log in first (home screen, top right)";
      return;
    }
    if (C.connected) lbRequestList();
    else M_Network.connect();
  }

  public function lbFiltered():Array<Dynamic>
  @:privateAccess
  {
    if (!C.lbOnlyMatching) return C.lbList;
    var out:Array<Dynamic> = [];
    for (l in C.lbList) if (l.matching != null && l.matching > 0) out.push(l);
    return out;
  }

  public function refreshLobbyRows():Void
  @:privateAccess
  {
    if (C.screenName != "lobbies") return;
    lbClear(C.lbDyn);
    C.lbDyn = [];
    C.lbRows = [];
    var list = lbFiltered();
    if (C.lbFirst > list.length - C.LB_SHOW) (C.lbFirst = list.length - C.LB_SHOW);
    if (C.lbFirst < 0) (C.lbFirst = 0);
    var mid:Float = FlxG.width / 2;
    var x0:Float = mid - 570;
    if (list.length == 0)
    {
      if (C.lbStatus != null && C.lbStatus.text == "loading lobbies...") C.lbStatus.text = "";
      var e = lbText(0, 220, C.lbOnlyMatching ? "no lobbies with ur mods rn" : "no lobbies rn, make one with CREATE!", 30, 0xFFAAAAAA, FlxG.width);
      cast(e, FlxText).alignment = "center";
      e.x = 0;
      return;
    }
    if (C.lbStatus != null && C.lbStatus.text == "loading lobbies...") C.lbStatus.text = "";
    var shown:Int = 0;
    for (i in C.lbFirst...list.length)
    {
      if (shown >= C.LB_SHOW) break;
      var top:Float = C.LB_TOP + shown * C.LB_ROW_H;
      if (top + C.LB_ROW_H - 8 > M_Screens2.visBottom() + 4) break;
      shown++;
      var l = list[i];
      var box = M_Screens.styledBox(1000, 104, 0xFF2B2E40, 4);
      box.x = x0;
      box.y = top;
      lbAdd(box);
      var pf = l.pfp != null && (C.PFP_LIST.indexOf("" + l.pfp) >= 0 || M_Profile.isRemotePfp("" + l.pfp)) ? "" + l.pfp : "default1";
      for (p in M_Screens.plainPfp(x0 + 12, top + 12, 80, pf)) C.lbDyn.push(p);
      lbText(x0 + 108, top + 2, "" + l.host, 32, 0xFFFFFFFF);
      lbText(x0 + 110, top + 42, lbDeviceName(l.device) + " - " + lbLangName(l.lang), 17, 0xFFFFFFFF);
      lbText(x0 + 110, top + 62, "gamemode - " + lbModeName(l.mode), 17, 0xFFFFFFFF);
      var m:Int = l.matching != null ? Std.int(l.matching) : 0;
      lbText(x0 + 110, top + 82, m + " MATCHING MOD" + (m == 1 ? "" : "S"), 17, m > 0 ? 0xFF7CFF3C : 0xFFFF4D4D);
      var n = new FlxText(0, 0, 0, l.n + "/" + l.max, 44);
      n.setFormat(M_Screens.digitFont(), 44, 0xFFFFFFFF, "right", FlxTextBorderStyle.OUTLINE, 0xFF000000);
      n.borderSize = 2;
      n.x = x0 + 1000 - 24 - n.width;
      n.y = top + (104 - n.height) / 2;
      lbAdd(n);
      var full = l.n >= l.max;
      var jb = lbBtn(x0 + 1010, top, 130, 104, full ? "FULL" : "JOIN", full ? 0xFF6A6A6A : 0xFF3BB54A, 34, true);
      C.lbRows.push({join: jb, code: "" + l.code, full: full});
    }
    // more below / above
    if (C.lbFirst > 0 || C.lbFirst + shown < list.length)
    {
      var more = lbText(0, M_Screens2.visBottom() - 22, (C.lbFirst + 1) + "-" + (C.lbFirst + shown) + " of " + list.length + "  (scroll for more)", 16, 0xFF888888, FlxG.width);
      cast(more, FlxText).alignment = "center";
      more.x = 0;
    }
  }

  public function gotLobbies(msg:Dynamic):Void
  @:privateAccess
  {
    C.lbList = [];
    try
    {
      var arr:Array<Dynamic> = msg.list;
      for (l in arr) C.lbList.push(l);
    }
    catch (e:Dynamic) {}
    refreshLobbyRows();
  }

  public function lbGo(intent:Dynamic):Void
  @:privateAccess
  {
    if (!M_Network.isLoggedIn())
    {
      if (C.lbStatus != null) C.lbStatus.text = "log in first (home screen, top right)";
      return;
    }
    C.lbIntent = intent;
    C.myRoomCode = null;
    C.lobbyCode = null;
    M_Screens.uiSound("confirmMenu", 1.0);
    M_Screens2.goCharPick("lobby");
  }

  public function updateLobbies(elapsed:Float):Void
  @:privateAccess
  {
    if (C.loginOpen)
    {
      M_Screens3.updateLogin(elapsed);
      return;
    }
    if (M_Screens.backPressed())
    {
      M_Screens.uiSound("cancelMenu", 1.0);
      M_Network.goScreen("menu");
      return;
    }
    C.lbPollT = C.lbPollT + (elapsed);
    if (C.lbPollT >= 3)
    {
      C.lbPollT = 0;
      lbRequestList();
    }
    // scroll a row at a time
    var list = lbFiltered();
    var move:Int = 0;
    try
    {
      if (FlxG.mouse.wheel != 0) move = FlxG.mouse.wheel > 0 ? -1 : 1;
    }
    catch (e:Dynamic) {}
    if (FlxG.keys.anyJustPressed([38, 87])) move = -1;
    if (FlxG.keys.anyJustPressed([40, 83])) move = 1;
    var before = C.lbDragAcc;
    var py:Dynamic = M_Screens2.pointerUiY();
    if (TouchUtil.justPressed && py != null)
    {
      C.dragging = true;
      C.dragLastY = py;
      C.dragMoved = 0;
      C.lbDragAcc = 0;
    }
    else if (C.dragging && TouchUtil.pressed && py != null)
    {
      var d:Float = py - C.dragLastY;
      C.dragLastY = py;
      C.dragMoved = C.dragMoved + (Math.abs(d));
      C.lbDragAcc = C.lbDragAcc + (d);
      if (C.lbDragAcc > C.LB_ROW_H * 0.7)
      {
        move = -1;
        C.lbDragAcc = 0;
      }
      else if (C.lbDragAcc < -C.LB_ROW_H * 0.7)
      {
        move = 1;
        C.lbDragAcc = 0;
      }
    }
    if (move != 0)
    {
      var nf = C.lbFirst + move;
      if (nf > list.length - C.LB_SHOW) nf = list.length - C.LB_SHOW;
      if (nf < 0) nf = 0;
      if (nf != C.lbFirst)
      {
        C.lbFirst = nf;
        refreshLobbyRows();
        return;
      }
    }
    if (M_Screens2.dragEnded()) return;

    if (lbHit(C.lbCreateBtn))
    {
      lbGo({create: true});
      return;
    }
    if (lbHit(C.lbCodeBtn))
    {
      M_Screens2.openPopup("code", false);
      return;
    }
    if (lbHit(C.lbRankedBtn))
    {
      M_Screens.uiSound("confirmMenu", 1.0);
      M_Network.goScreen("mode");
      return;
    }
    if (lbHit(C.lbFilterBtn))
    {
      C.lbOnlyMatching = !C.lbOnlyMatching;
      C.lbFilterBtn.txt.text = C.lbOnlyMatching ? "MATCHING" : "ALL";
      C.lbFilterBtn.txt.x = C.lbFilterBtn.box.x + (C.lbFilterBtn.box.width - C.lbFilterBtn.txt.width) / 2;
      C.lbFirst = 0;
      M_Screens.uiSound("scrollMenu", 1.0);
      refreshLobbyRows();
      return;
    }
    for (r in C.lbRows)
    {
      if (lbHit(r.join))
      {
        if (r.full)
        {
          M_Screens.uiSound("cancelMenu", 1.0);
          if (C.lbStatus != null) C.lbStatus.text = "that lobby is full";
          return;
        }
        lbGo({join: r.code});
        return;
      }
    }
  }

  // ---------- inside a lobby

  /** every song mod u have: title, description, icon (for the YOUR MODS list) */
  public function myModInfos():Array<Dynamic>
  @:privateAccess
  {
    if (C.modInfoCache != null) return C.modInfoCache;
    var out:Array<Dynamic> = [];
    var seen:Array<String> = [];
    for (f in M_Songs.modFolders())
    {
      if (!M_Chat.isSongMod(f)) continue;
      var t = "" + f.dir;
      var desc = "";
      try
      {
        var meta = FileUtil.readJSONFromPath(f.path + "/_polymod_meta.json");
        if (meta != null)
        {
          if (meta.title != null) t = "" + meta.title;
          if (meta.description != null) desc = "" + meta.description;
        }
      }
      catch (e:Dynamic) {}
      var k = M_Songs.simpleName(t);
      if (k == "" || k == "fnfonline" || k == "fnfonlineadmin" || seen.indexOf(k) >= 0) continue;
      seen.push(k);
      out.push({key: k, title: t, desc: desc, icon: f.path + "/_polymod_icon.png"});
    }
    C.modInfoCache = out;
    return out;
  }

  public function lbSendIntent():Void
  @:privateAccess
  {
    if (C.lbIntent == null || !C.connected) return;
    var m = lbInfoMsg();
    if (C.lbIntent.create == true)
    {
      m.t = "create_room";
      m.lobby = true;
      m.rules = C.roomRules;
      if (C.myRoomCode != null)
      {
        m.code = C.myRoomCode; // reconnected: keep the same lobby
      }
      else
      {
        Reflect.setField(m, "public", C.lbIntent.priv != true);
        m.mode = "bo3";
        m.winBy = "acc";
      }
    }
    else
    {
      m.t = "join_room";
      m.code = "" + C.lbIntent.join;
    }
    M_Network.send(m);
  }

  public function buildLobby():Void
  @:privateAccess
  {
    C.matched = false;
    C.lbDyn = [];
    C.lbChatDyn = [];
    C.lbArrows = [];
    C.lbData = null;
    C.lbChat = [];
    C.lbModFirst = 0;
    C.loginOpen = false;
    C.loginParts = [];
    C.lbIsHost = C.lbIntent != null && C.lbIntent.create == true;
    if (C.lbIntent != null && C.lbIntent.join != null) (C.lobbyCode = "" + C.lbIntent.join);
    var mid:Float = FlxG.width / 2;
    var L:Float = mid - 575;
    var M:Float = mid - 115;
    var R:Float = mid + 165;

    // YOUR MODS
    var mb = M_Screens.styledBox(450, 252, 0xFF2B2E40, 4);
    mb.x = L;
    mb.y = 8;
    C.onlineState.add(mb);
    var mh = new FlxText(L + 12, 12, 0, "YOUR MODS", 22);
    mh.setFormat(M_Screens.digitFont(), 22, 0xFFFFFFFF, "left", FlxTextBorderStyle.OUTLINE, 0xFF000000);
    C.onlineState.add(mh);
    C.lbModUp = lbBtn(L + 450 - 62, 14, 52, 40, "UP", 0xFF5A5F7A, 18);
    C.lbModDown = lbBtn(L + 450 - 62, 210, 52, 40, "DN", 0xFF5A5F7A, 18);

    // SETTINGS
    var sb = M_Screens.styledBox(450, 250, 0xFF2B2E40, 4);
    sb.x = L;
    sb.y = 270;
    C.onlineState.add(sb);

    // CHAT
    var cb = M_Screens.styledBox(270, 400, 0xFF2B2E40, 4);
    cb.x = M;
    cb.y = 8;
    C.onlineState.add(cb);
    var ch = new FlxText(M, 12, 270, "CHAT", 28);
    ch.setFormat(M_Screens.digitFont(), 28, 0xFFFFFFFF, "center", FlxTextBorderStyle.OUTLINE, 0xFF000000);
    C.onlineState.add(ch);
    C.lbChatBar = lbBtn(M + 10, 352, 250, 46, "tap to chat", 0xFF1B1D2B, 18);

    // START
    (C.lbStartBtn = lbBtn(M, 420, 270, 100, "START", 0xFF3BB54A, 46));

    M_Screens.addBackButton();
    lbRefresh();
    if (!C.connected) M_Network.connect();
    else lbSendIntent();
  }

  /** settings + players + mods + start (the chat has its own) */
  public function lbRefresh():Void
  @:privateAccess
  {
    if (C.screenName != "lobby") return;
    lbClear(C.lbDyn);
    C.lbDyn = [];
    C.lbArrows = [];
    var mid:Float = FlxG.width / 2;
    var L:Float = mid - 575;
    var R:Float = mid + 165;
    var d = C.lbData;
    var info:Array<Dynamic> = [];
    try
    {
      if (d != null && d.info != null)
      {
        var arr:Array<Dynamic> = d.info;
        for (p in arr) info.push(p);
      }
    }
    catch (e:Dynamic) {}
    var settings:Dynamic = d != null && d.settings != null ? d.settings : {mode: "bo3", winBy: "acc", "public": C.lbIntent != null && C.lbIntent.create == true && C.lbIntent.priv != true};
    var n:Int = info.length;

    // players (right side, 4 slots)
    for (i in 0...4)
    {
      var y:Float = 8 + i * 128;
      var box = M_Screens.styledBox(410, 118, 0xFF2B2E40, 4);
      box.x = R;
      box.y = y;
      lbAdd(box);
      if (i < n)
      {
        var p = info[i];
        var pf = p.pfp != null && (C.PFP_LIST.indexOf("" + p.pfp) >= 0 || M_Profile.isRemotePfp("" + p.pfp)) ? "" + p.pfp : "default1";
        for (s in M_Screens.plainPfp(R + 12, y + 12, 94, pf)) C.lbDyn.push(s);
        lbText(R + 118, y + 8, "" + p.name, 30, 0xFFFFFFFF);
        lbText(R + 120, y + 50, lbDeviceName(p.device) + " - " + lbLangName(p.lang), 18, 0xFFFFFFFF);
        if (p.host == true) lbText(R + 120, y + 78, "HOST", 18, 0xFF34E0FF);
      }
      else
      {
        var e = lbText(R, y + 42, d == null ? "" : "EMPTY", 26, 0xFF6A6A6A, 410);
        cast(e, FlxText).alignment = "center";
      }
    }

    // settings
    lbText(L + 12, 278, "SETTINGS", 22, 0xFFFFFFFF);
    if (!C.lbIsHost) lbText(L + 140, 282, "ONLY THE HOST CAN CHANGE THESE", 15, 0xFF34E0FF);
    var party = n >= 3;
    var rows:Array<Dynamic> = [
      {label: "WINNER BY", value: settings.winBy == "score" ? "SCORE" : "ACCURACY", what: "winBy", can: true},
      {label: "GAMEMODE", value: party ? "PARTY" : (settings.mode == "classic" ? "CLASSIC" : "BEST OF 3"), what: "mode", can: !party},
      {label: "LOBBY", value: Reflect.field(settings, "public") == true ? "PUBLIC" : "PRIVATE", what: "public", can: true},
      {label: "CODE", value: d != null && d.code != null ? "" + d.code : (C.myRoomCode != null ? C.myRoomCode : "-----"), what: "", can: false}
    ];
    for (i in 0...rows.length)
    {
      var r = rows[i];
      var y:Float = 316 + i * 50;
      lbText(L + 12, y + 6, r.label, 20, 0xFFFFFFFF);
      var v = lbText(L + 245, y + 4, r.value, 22, r.what == "" ? 0xFF7CFF3C : 0xFFFFFFFF, 155);
      cast(v, FlxText).alignment = "center";
      if (C.lbIsHost && r.can)
      {
        var lb = lbBtn(L + 200, y, 40, 38, "<", 0xFF5A5F7A, 22, true);
        var rb = lbBtn(L + 402, y, 40, 38, ">", 0xFF5A5F7A, 22, true);
        C.lbArrows.push({btn: lb, what: r.what});
        C.lbArrows.push({btn: rb, what: r.what});
      }
    }

    // ur mods + how many others in the lobby have them
    var mods = myModInfos();
    var counts:Dynamic = d != null ? d.modCounts : null;
    if (mods.length == 0) lbText(L + 12, 60, "no song mods installed", 18, 0xFFAAAAAA);
    if (C.lbModFirst > mods.length - 3) (C.lbModFirst = mods.length - 3);
    if (C.lbModFirst < 0) (C.lbModFirst = 0);
    for (k in 0...3)
    {
      var idx = C.lbModFirst + k;
      if (idx >= mods.length) break;
      var mi = mods[idx];
      var y:Float = 48 + k * 68;
      var icon = new FlxSprite(L + 12, y);
      var ok = false;
      try
      {
        if (FileUtil.fileExists(mi.icon))
        {
          var bmp = BitmapData.fromFile(mi.icon);
          if (bmp != null)
          {
            icon.loadGraphic(bmp);
            ok = true;
          }
        }
      }
      catch (e:Dynamic) {}
      if (!ok) icon.makeGraphic(58, 58, 0xFF4A4F6A);
      icon.setGraphicSize(58, 58);
      icon.updateHitbox();
      icon.x = L + 12;
      icon.y = y;
      icon.antialiasing = true;
      lbAdd(icon);
      var title:String = "" + mi.title;
      if (title.length > 28) title = title.substr(0, 27) + ".";
      lbText(L + 80, y - 2, title.toUpperCase(), 20, 0xFFFFFFFF);
      var desc:String = "" + mi.desc;
      desc = desc.split("\n").join(" ");
      if (desc.length > 40) desc = desc.substr(0, 39) + ".";
      if (desc != "") lbText(L + 82, y + 20, desc.toUpperCase(), 13, 0xFFCCCCCC);
      var cnt:Int = 0;
      try
      {
        if (counts != null)
        {
          var carr:Array<Dynamic> = counts;
          for (cc in carr) if (cc.k == mi.key) cnt = Std.int(cc.n);
        }
      }
      catch (e:Dynamic) {}
      lbText(L + 82, y + 38, "PEOPLE IN YOUR LOBBY WITH THIS MOD: " + cnt, 13, cnt > 0 ? 0xFF7CFF3C : 0xFFFF4D4D);
    }
    var many = mods.length > 3;
    C.lbModUp.box.visible = many;
    C.lbModUp.txt.visible = many;
    C.lbModDown.box.visible = many;
    C.lbModDown.txt.visible = many;

    // START
    if (C.lbStartBtn != null)
    {
      var canStart = C.lbIsHost && n >= 2;
      C.lbStartBtn.txt.text = C.lbIsHost ? "START" : "WAITING";
      cast(C.lbStartBtn.txt, FlxText).size = C.lbIsHost ? 46 : 30;
      C.lbStartBtn.txt.x = C.lbStartBtn.box.x + (C.lbStartBtn.box.width - C.lbStartBtn.txt.width) / 2;
      C.lbStartBtn.txt.y = C.lbStartBtn.box.y + (C.lbStartBtn.box.height - C.lbStartBtn.txt.height) / 2;
      C.lbStartBtn.box.color = canStart ? 0xFFFFFFFF : 0xFF777777;
      C.lbStartBtn.txt.alpha = canStart ? 1 : 0.6;
    }
    if (d == null)
    {
      var w = lbText(R, 525, C.lbIntent != null && C.lbIntent.create == true ? "making ur lobby..." : "joining...", 20, 0xFFFFD84A, 410);
      cast(w, FlxText).alignment = "center";
    }
  }

  public function lbRefreshChat():Void
  @:privateAccess
  {
    if (C.screenName != "lobby") return;
    lbClear(C.lbChatDyn);
    C.lbChatDyn = [];
    var M:Float = FlxG.width / 2 - 115;
    var bottom:Float = 346;
    var i = C.lbChat.length - 1;
    while (i >= 0)
    {
      var c = C.lbChat[i];
      var t = new FlxText(M + 10, 0, 250, c.from + ": " + c.text, 16);
      t.setFormat(M_Chat.chatFont("" + c.text), 16, 0xFFFFFFFF, "left", FlxTextBorderStyle.OUTLINE, 0xFF000000);
      t.borderSize = 1;
      if (bottom - t.height < 46)
      {
        t.destroy();
        break;
      }
      bottom -= t.height + 2;
      t.y = bottom;
      C.onlineState.add(t);
      C.lbChatDyn.push(t);
      i--;
    }
  }

  public function gotLobbyUpdate(msg:Dynamic):Void
  @:privateAccess
  {
    if (C.screenName != "lobby" || C.matched) return;
    C.lbData = msg;
    C.lbIsHost = msg.you == "host";
    if (msg.code != null)
    {
      if (C.lbIsHost) (C.myRoomCode = "" + msg.code);
      else (C.lobbyCode = "" + msg.code);
    }
    if (msg.chat != null)
    {
      C.lbChat = [];
      var arr:Array<Dynamic> = msg.chat;
      for (c in arr) C.lbChat.push(c);
      lbRefreshChat();
    }
    lbRefresh();
  }

  public function gotLobbyChat(msg:Dynamic):Void
  @:privateAccess
  {
    if (C.screenName != "lobby") return;
    C.lbChat.push({from: "" + msg.from, text: "" + msg.text});
    if (C.lbChat.length > 30) C.lbChat.shift();
    lbRefreshChat();
    M_Screens.uiSound("scrollMenu", 0.4);
  }

  /** out of the lobby, back to the list (with a reason) */
  public function lbLeave(note:String):Void
  @:privateAccess
  {
    C.lbNote = note == null ? "" : note;
    C.myRoomCode = null;
    C.lobbyCode = null;
    M_Network.goScreen("lobbies");
  }

  public function updateLobby(elapsed:Float):Void
  @:privateAccess
  {
    if (C.loginOpen)
    {
      M_Screens3.updateLogin(elapsed);
      return;
    }
    if (M_Screens.backPressed())
    {
      M_Screens.uiSound("cancelMenu", 1.0);
      if (C.connected && !C.matched) M_Network.send({t: "cancel"});
      lbLeave("");
      return;
    }
    if (C.matched) return;
    if (lbHit(C.lbChatBar))
    {
      C.chatDraft = "";
      M_Screens2.openPopup("chat", false);
      return;
    }
    if (C.lbModUp != null && lbHit(C.lbModUp))
    {
      C.lbModFirst = C.lbModFirst - 1;
      M_Screens.uiSound("scrollMenu", 0.6);
      lbRefresh();
      return;
    }
    if (C.lbModDown != null && lbHit(C.lbModDown))
    {
      C.lbModFirst = C.lbModFirst + 1;
      M_Screens.uiSound("scrollMenu", 0.6);
      lbRefresh();
      return;
    }
    if (C.lbIsHost)
    {
      var settings:Dynamic = C.lbData != null && C.lbData.settings != null ? C.lbData.settings : null;
      for (a in C.lbArrows)
      {
        if (!lbHit(a.btn) || settings == null) continue;
        M_Screens.uiSound("scrollMenu", 1.0);
        if (a.what == "winBy") M_Network.send({t: "lobby_set", winBy: settings.winBy == "score" ? "acc" : "score"});
        else if (a.what == "mode") M_Network.send({t: "lobby_set", mode: settings.mode == "classic" ? "bo3" : "classic"});
        else if (a.what == "public") M_Network.send({t: "lobby_set", "public": Reflect.field(settings, "public") != true});
        return;
      }
      var n:Int = 0;
      try
      {
        var arr:Array<Dynamic> = C.lbData.info;
        n = arr.length;
      }
      catch (e:Dynamic) {}
      if (lbHit(C.lbStartBtn) || (M_Screens.keyAccept() && n >= 2))
      {
        if (n < 2)
        {
          M_Screens.uiSound("cancelMenu", 1.0);
          return;
        }
        M_Screens.uiSound("confirmMenu", 1.0);
        C.lbStartBtn.txt.text = "...";
        M_Network.send({t: "start_room"});
        return;
      }
    }
  }

  /** the server says whos in the room */
  public function gotLobby(msg:Dynamic):Void
  @:privateAccess
  {
    if (C.screenName != "private" || C.matched || C.statusText == null) return;
    C.lobbyPlayers = [];
    var list:Array<Dynamic> = msg.players;
    for (n in list) C.lobbyPlayers.push("" + n);
    var n = C.lobbyPlayers.length;
    var kind = n <= 2 ? "1v1" : n + " player party";
    var pf:Array<Dynamic> = msg.pfps;
    showLobbyFrames(C.lobbyPlayers, pf);
    if (msg.you == "host")
    {
      if (C.startRoomBtn != null) C.startRoomBtn.visible = n >= 2;
      C.statusText.text = n < 2 ? "code: " + C.myRoomCode + "  |  waiting for people to join (up to 3)..."
        : "in ur room: " + C.lobbyPlayers.join(", ") + "  (" + n + "/4)\npress START for a " + kind + ", or wait for more";
      if (n >= 2) M_Screens.uiSound("scrollMenu", 1.0);
    }
    else
    {
      C.lobbyCode = "" + msg.code;
      for (p in C.privateParts) p.visible = false;
      M_Colors.hideRuleToggles();
      C.statusText.text = "in " + msg.host + "s room: " + C.lobbyPlayers.join(", ") + "  (" + n + "/4)\nwaiting for " + msg.host + " to press START...";
    }
  }

  public function lobbyClosed(msg:Dynamic):Void
  @:privateAccess
  {
    if (C.screenName != "private" || C.matched) return;
    C.lobbyCode = null;
    showLobbyFrames([], null);
    M_Screens.uiSound("cancelMenu", 1.0);
    for (p in C.privateParts) p.visible = true;
    for (r in C.ruleTexts) r.t.visible = true;
    M_Colors.refreshRules();
    if (C.statusText != null) C.statusText.text = "" + msg.msg;
  }

  public function buildPrivate():Void
  @:privateAccess
  {
    C.matched = false;
    C.privateAction = null;
    C.privateParts = [];
    C.privateSel = 0;
    C.loginOpen = false;
    C.loginParts = [];

    var title = M_Screens.bigText(0, FlxG.height * 0.08, "PRIVATE ROOM");
    title.screenCenter(FlxAxes.X);
    C.onlineState.add(title);

    C.boxPairs = [];
    C.lobbyFrameParts = [];
    C.createBtn = pairedLabel("CREATE", FlxG.height * 0.27, C.COL_GREEN, 420);
    C.joinBtn = pairedLabel("JOIN", FlxG.height * 0.42, C.COL_BLUE, 420);

    // room code: big digital numbers in a box
    (C.codeBox = M_Screens.styledBox(520, 130, C.COL_NAVY, 8));
    C.codeBox.screenCenter(FlxAxes.X);
    C.codeBox.y = 112;
    C.codeBox.visible = false;
    C.onlineState.add(C.codeBox);
    C.codeText = M_Screens.makeText(0, "", 96);
    C.codeText.color = 0xFF7CFF3C;
    C.codeText.y = C.codeBox.y + (130 - C.codeText.height) / 2;
    C.codeText.visible = false;
    C.onlineState.add(C.codeText);
    C.boxPairs.push({lbl: C.codeText, box: C.codeBox});
    C.copyCodeBtn = pairedLabel("COPY CODE", 395, C.COL_ORANGE, 500);
    C.copyCodeBtn.visible = false;
    C.startRoomBtn = pairedLabel("START", 490, C.COL_GREEN, 360);
    C.startRoomBtn.visible = false;
    syncPairs();
    C.myRoomCode = null;
    C.lobbyCode = null;
    C.lobbyPlayers = [];

    C.statusText = M_Screens.makeText(FlxG.height - 120, "make a room and send the code to a friend,\nor join theirs", 26);
    C.onlineState.add(C.statusText);
    M_Screens.addBackButton();

    C.privateParts = [C.createBtn, C.joinBtn];
    refreshPrivateSel();
    M_Colors.addRuleToggles(FlxG.height * 0.42 + 95);

    // FRIENDS > JOIN: get in their room (the server knows the code)
    if (C.joinFriendName != null)
    {
      var f = C.joinFriendName;
      C.joinFriendName = null;
      for (p in C.privateParts) p.visible = false;
      M_Colors.hideRuleToggles();
      C.statusText.text = "joining " + f + "s room...";
      doPrivate({t: "join_friend", name: f});
    }
    // came from an invite: join their room right away
    else if (C.joinCode != null)
    {
      var c = C.joinCode;
      C.joinCode = null;
      for (p in C.privateParts) p.visible = false;
      M_Colors.hideRuleToggles();
      joinRoom(c);
    }
    // inviting a friend: make a room, then invite them to it
    else if (C.inviteTarget != null)
    {
      for (p in C.privateParts) p.visible = false;
      M_Colors.hideRuleToggles();
      C.statusText.text = "making a room for " + C.inviteTarget + "...";
      doPrivate({t: "create_room", rules: C.roomRules});
    }
  }

  public function refreshPrivateSel():Void
  @:privateAccess
  {
    C.createBtn.alpha = C.privateSel == 0 ? 1.0 : 0.6;
    C.joinBtn.alpha = C.privateSel == 1 ? 1.0 : 0.6;
    syncPairs();
  }

  public function pairedLabel(text:String, y:Float, color:Int, w:Int):Dynamic
  @:privateAccess
  {
    var box = M_Screens.styledBox(w, 92, color, 8);
    box.screenCenter(FlxAxes.X);
    box.y = y;
    C.onlineState.add(box);
    var t = M_Screens.bigText(0, 0, text);
    t.x = box.x + (box.width - t.width) / 2;
    t.y = box.y + (box.height - t.height) / 2;
    C.onlineState.add(t);
    C.boxPairs.push({lbl: t, box: box});
    return t;
  }

  public function syncPairs():Void
  @:privateAccess
  {
    for (p in C.boxPairs)
    {
      try
      {
        p.box.visible = p.lbl.visible;
        p.box.alpha = p.lbl.alpha;
        p.box.color = p.lbl.alpha < 0.9 ? 0xFF8A8A8A : 0xFFFFFFFF;
      }
      catch (e:Dynamic) {}
    }
  }

  public function pairClick(lbl:Dynamic):Bool
  @:privateAccess
  {
    if (lbl == null || !lbl.visible) return false;
    if (M_Screens.clicked(lbl)) return true;
    for (p in C.boxPairs) if (p.lbl == lbl) return M_Screens.clicked(p.box);
    return false;
  }

  /** whos in the room, in frames */
  public function showLobbyFrames(names:Array<String>, pfps:Array<Dynamic>):Void
  @:privateAccess
  {
    for (p in C.lobbyFrameParts)
    {
      try
      {
        C.onlineState.remove(p, true);
        p.destroy();
      }
      catch (e:Dynamic) {}
    }
    C.lobbyFrameParts = [];
    var size:Float = 84;
    var gap:Float = 70;
    var totalW = names.length * size + (names.length - 1) * gap;
    var x = (FlxG.width - totalW) / 2;
    var y:Float = C.codeText != null && C.codeText.visible ? 258 : 150;
    for (i in 0...names.length)
    {
      var pf = pfps != null && i < pfps.length && (C.PFP_LIST.indexOf("" + pfps[i]) >= 0 || M_Profile.isRemotePfp("" + pfps[i])) ? "" + pfps[i] : "default1";
      var parts = M_Screens.pfpCard(x + i * (size + gap), y, size, pf, names[i] + (i == 0 ? " (host)" : ""));
      for (p in parts) C.lobbyFrameParts.push(p);
    }
  }

  public function doPrivate(action:Dynamic):Void
  @:privateAccess
  {
    C.privateAction = action;
    if (C.connected) M_Network.send(action);
    else
    {
      C.statusText.text = "connecting...";
      M_Network.connect();
    }
  }

  public function joinRoom(code:String):Void
  @:privateAccess
  {
    C.lobbyCode = code;
    C.statusText.text = "joining " + code + "...";
    doPrivate({t: "join_room", code: code});
  }

  public function roomCreated(code:String):Void
  @:privateAccess
  {
    if (C.screenName != "private" || C.matched) return;
    var again = C.myRoomCode == code;
    C.myRoomCode = code;
    for (p in C.privateParts) p.visible = false;
    M_Colors.hideRuleToggles();
    C.codeText.text = code;
    C.codeText.visible = true;
    C.copyCodeBtn.visible = true;
    C.statusText.text = "ur room code. send it to ur friends (up to 3)!\nkeep the game open, then press START";
    if (!again) M_Screens.uiSound("confirmMenu", 1.0);
    if (C.inviteTarget != null)
    {
      M_Network.send({t: "invite", name: C.inviteTarget, code: code});
      C.statusText.text = "inviting " + C.inviteTarget + "...";
      C.inviteTarget = null;
    }
  }

  public function updatePrivate(elapsed:Float):Void
  @:privateAccess
  {
    syncPairs();
    if (C.loginOpen)
    {
      M_Screens3.updateLogin(elapsed);
      return;
    }
    if (M_Screens.backPressed())
    {
      M_Screens.uiSound("cancelMenu", 1.0);
      if (C.connected) M_Network.send({t: C.matched ? "leave" : "cancel"});
      M_Network.disconnect();
      C.matched = false;
      C.matchActive = false;
      M_Network.goScreen("menu");
      return;
    }
    if (!C.matched && C.copyCodeBtn != null && C.copyCodeBtn.visible && C.myRoomCode != null && pairClick(C.copyCodeBtn))
    {
      try
      {
        ClipboardUtil.setClipboard(C.myRoomCode);
        C.statusText.text = "copied " + C.myRoomCode + "! send it to ur friend\nkeep the game open, waiting for them to join...";
      }
      catch (e:Dynamic)
      {
        C.statusText.text = "couldnt copy, just type it: " + C.myRoomCode;
      }
      M_Screens.uiSound("confirmMenu", 1.0);
      return;
    }
    if (!C.matched && C.startRoomBtn != null && C.startRoomBtn.visible && (pairClick(C.startRoomBtn) || M_Screens.keyAccept()))
    {
      M_Screens.uiSound("confirmMenu", 1.0);
      C.startRoomBtn.visible = false;
      C.statusText.text = "starting...";
      M_Network.send({t: "start_room"});
      return;
    }
    if (C.matched || !C.createBtn.visible) return;
    if (M_Colors.updateRuleToggles()) return;

    if (FlxG.keys.anyJustPressed([38, 87, 40, 83]))
    {
      C.privateSel = C.privateSel == 0 ? 1 : 0;
      refreshPrivateSel();
      M_Screens.uiSound("scrollMenu", 0.4);
    }
    var pickCreate = pairClick(C.createBtn) || (M_Screens.keyAccept() && C.privateSel == 0);
    var pickJoin = pairClick(C.joinBtn) || (M_Screens.keyAccept() && C.privateSel == 1);
    if (pickCreate)
    {
      M_Screens.uiSound("scrollMenu", 1.0);
      C.statusText.text = "making a room...";
      doPrivate({t: "create_room", rules: C.roomRules});
    }
    else if (pickJoin)
    {
      M_Screens2.openPopup("code", false);
    }
  }
}
