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

class FNFOnlineScreens3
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
  public var M_Screens:FNFOnlineScreens = null;
  public var M_Screens2:FNFOnlineScreens2 = null;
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
    M_Screens = C.M_Screens;
    M_Screens2 = C.M_Screens2;
    M_Songs = C.M_Songs;
    M_Spectate = C.M_Spectate;
    M_Stickers = C.M_Stickers;
  }


  public function closeLogin(saved:Bool):Void
  @:privateAccess
  {
    if (C.useTextEvents)
    {
      try
      {
        FlxG.stage.window.onTextInput.remove(C.textFn);
        FlxG.stage.window.textInputEnabled = false;
      }
      catch (e:Dynamic) {}
    }
    try
    {
      if (C.kbFn != null) FlxG.stage.removeEventListener("keyDown", C.kbFn);
    }
    catch (e:Dynamic) {}
    C.kbFn = null;
    C.kbFnOk = false;
    C.keyChars = "";
    try
    {
      if (C.keyFn != null) FlxG.stage.window.onKeyDown.remove(C.keyFn);
      FlxG.stage.window.textInputEnabled = false; // closes the phone keyboard
    }
    catch (e:Dynamic) {}
    C.useTextEvents = false;
    C.textFn = null;
    C.keyFn = null;

    for (p in C.loginParts)
    {
      C.onlineState.remove(p, true);
      p.destroy();
    }
    C.loginParts = [];
    C.loginOpen = false;
    M_Screens.refreshUser();
    if (saved && C.loginPlayAfter)
    {
      M_Screens.refreshMenuSel(false);
      M_Screens2.menuAccept();
    }
    else if (saved && C.popupMode == "password" && C.screenName == "menu")
    {
      M_Network.goScreen("menu"); // LOGIN -> LOG OUT
    }
  }

  public function popupMaxLen():Int
  @:privateAccess
  {
    if (C.popupMode == "name" || C.popupMode == "friend" || C.popupMode == "rename" || C.popupMode == "myname") return C.NAME_MAXLEN;
    if (C.popupMode == "announce" || C.popupMode == "dm" || C.popupMode == "report") return 120;
    if (C.popupMode == "chat") return 200;
    if (C.popupMode == "news") return 300;
    if (C.popupMode == "ban" || C.popupMode == "timeout") return 90;
    if (C.popupMode == "blockword") return 30;
    if (C.popupMode == "badge" || C.popupMode == "mute") return 10;
    if (C.popupMode == "rating") return 5;
    return 64;
  }

  public function onTyped(text:String):Void
  @:privateAccess
  {
    if (!C.loginOpen || text == null) return;
    for (i in 0...text.length)
    {
      var c = text.charCodeAt(i);
      if (c == 10 || c == 13)
      {
        C.wantSubmit = true;
        continue;
      }
      if (c == 32 && (C.popupMode == "announce" || C.popupMode == "dm"))
      {
        if (C.nameInput.length < popupMaxLen()) (C.nameInput = C.nameInput + (" "));
        continue;
      }
      if (c == 32 && C.SPACE_MODES.indexOf(C.popupMode) >= 0)
      {
        if (C.nameInput.length < popupMaxLen()) (C.nameInput = C.nameInput + (" "));
        continue;
      }
      if (c == 32)
      {
        showHintError("no spaces allowed");
        continue;
      }
      if (C.popupMode == "chat" || C.popupMode == "blockword")
      {
        if (!M_Chat.chatCharOk(c)) continue;
      }
      else if (c < 33 || c > 126) continue;
      if (C.popupMode == "server" && !serverCharOk(c)) continue;
      if (C.popupMode == "code")
      {
        // codes are letters and numbers, always uppercase
        if (!((c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122))) continue;
        if (C.nameInput.length >= 5) break;
        C.nameInput = C.nameInput + (text.charAt(i).toUpperCase());
        continue;
      }
      if (C.authBusy) return;
      if (C.nameInput.length >= popupMaxLen())
      {
        showHintError("max " + popupMaxLen() + " characters");
        break;
      }
      C.nameInput = C.nameInput + (text.charAt(i));
    }
  }

  /** drops the phone keyboard, tapping the box brings it back */
  public function hideKeyboard():Void
  @:privateAccess
  {
    try
    {
      FlxG.stage.window.textInputEnabled = false;
    }
    catch (e:Dynamic) {}
  }

  public function showHintError(msg:String):Void
  @:privateAccess
  {
    C.hintFlash = 3;
    C.loginHint.text = msg;
    C.loginHint.color = 0xFFFF5555;
  }

  public function refreshLogin():Void
  @:privateAccess
  {
    var cursor = (Std.int(C.cursorTime * 2) % 2 == 0) ? "_" : " ";
    var shown = C.nameInput;
    if (C.popupMode == "password" || C.popupMode == "oldpass" || C.popupMode == "newpass")
    {
      // hide the password
      shown = "";
      for (i in 0...C.nameInput.length) shown += "*";
    }
    if (C.popupMode == "chat" || C.popupMode == "blockword")
    {
      if (C.chatNormalFont == null) (C.chatNormalFont = cast(C.loginNameText, FlxText).font);
      var wantFont = M_Chat.chatFont(shown) == M_Screens.digitFont() ? C.chatNormalFont : M_Chat.unicodeFont();
      if (cast(C.loginNameText, FlxText).font != wantFont) cast(C.loginNameText, FlxText).font = wantFont;
    }
    C.loginNameText.text = shown + (C.authBusy ? "" : cursor);
    C.loginOk.alpha = (!C.authBusy && popupValid(C.nameInput)) ? 1.0 : 0.4;
    if (C.loginOkBox != null) C.loginOkBox.alpha = C.loginOk.alpha;
    if (C.authBusy)
    {
      C.loginHint.text = C.authTime > 4 ? "waking up the server, can take a minute..." : "logging in...";
      C.loginHint.color = 0xFFFFFFFF;
    }
    else if (C.hintFlash <= 0)
    {
      if (C.popupMode == "server") C.loginHint.text = "like https://name.onrender.com or 192.168.1.5:7777";
      else if (C.popupMode == "code") C.loginHint.text = "the 5 letter code ur friend got";
      else if (C.popupMode == "password") C.loginHint.text = C.PASS_MINLEN + "+ characters. new name = new account";
      else if (C.popupMode == "friend") C.loginHint.text = "their account name";
      else if (C.popupMode == "chat") C.loginHint.text = "enter to send";
      else if (C.popupMode == "oldpass") C.loginHint.text = "type ur current password";
      else if (C.popupMode == "report") C.loginHint.text = "why? (cheating, toxic, name...)";
      else if (C.popupMode == "myname") C.loginHint.text = "only once a month! (3-16, no spaces)";
      else if (C.popupMode == "newpass") C.loginHint.text = C.PASS_MINLEN + "+ characters, no spaces";
      else C.loginHint.text = C.NAME_MINLEN + "-" + C.NAME_MAXLEN + " letters, numbers or symbols, no spaces";
      if (C.popupMode == "search") C.loginHint.text = "part of a name. empty = show everyone";
      if (C.popupMode == "announce") C.loginHint.text = "everyone online sees this (max 120)";
      if (C.popupMode == "dm") C.loginHint.text = "only " + C.infoName + " sees this";
      if (C.popupMode == "ban") C.loginHint.text = "how long + reason: 30m / 2h / 1d / 7d / forever, like: 1d toxic";
      if (C.popupMode == "mute") C.loginHint.text = "how long: 30m / 2h / 1d / forever";
      if (C.popupMode == "badge") C.loginHint.text = "like VIP, TESTER, MOD (max 10). empty = remove";
      if (C.popupMode == "rating") C.loginHint.text = "number, 1000 = start, 1500 = CHAMPION";
      if (C.popupMode == "rename") C.loginHint.text = "their new name (3-16, no spaces)";
      if (C.popupMode == "news") C.loginHint.text = "everyone sees this once. empty = back to normal";
      if (C.popupMode == "blockmod") C.loginHint.text = "the mods name (like in its title)";
      if (C.popupMode == "timeout") C.loginHint.text = "how long + reason: 5m / 30m / 1h / 1d, like: 10m spamming (cant play or chat)";
      if (C.popupMode == "blockword") C.loginHint.text = "this word gets *** in every chat + cant be in names";
      C.loginHint.color = 0xFFAAAAAA;
    }
  }

  public function serverCharOk(c:Int):Bool
  @:privateAccess
  {
    // letters, numbers, dot, dash, colon
    return (c >= 47 && c <= 58) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 46 || c == 45 || c == 95;
  }

  public function passIsValid(v:String):Bool
  @:privateAccess
  {
    if (v == null || v.length < C.PASS_MINLEN || v.length > C.PASS_MAXLEN) return false;
    for (i in 0...v.length)
    {
      var c = v.charCodeAt(i);
      if (c < 33 || c > 126) return false;
    }
    return true;
  }

  public function popupValid(v:String):Bool
  @:privateAccess
  {
    if (C.popupMode == "friend") return M_Screens2.nameIsValid(v);
    if (C.popupMode == "chat" || C.popupMode == "report") return true;
    if (C.popupMode == "myname") return M_Screens2.nameIsValid(v);
    if (C.popupMode == "oldpass" || C.popupMode == "newpass") return passIsValid(v);
    if (C.popupMode == "announce" || C.popupMode == "dm") return v != null && M_Screens2.trimStr(v).length > 0;
    if (C.popupMode == "ban" || C.popupMode == "mute" || C.popupMode == "blockmod" || C.popupMode == "timeout") return v != null && M_Screens2.trimStr(v).length > 0;
    if (C.popupMode == "blockword") return v != null && M_Screens2.trimStr(v).length >= 2;
    if (C.popupMode == "badge" || C.popupMode == "news") return true;
    if (C.popupMode == "rating") return v != null && !Math.isNaN(Std.parseFloat(v));
    if (C.popupMode == "rename") return M_Screens2.nameIsValid(v);
    if (C.popupMode == "search") return true;
    if (C.popupMode == "server") return v != null && v.length >= 3;
    if (C.popupMode == "code") return v != null && v.length == 5;
    if (C.popupMode == "password") return passIsValid(v);
    return M_Screens2.nameIsValid(v);
  }

  /** name step done, ask for the password in the same box */
  public function goPasswordStep(name:String):Void
  @:privateAccess
  {
    C.pendingName = name;
    C.popupMode = "password";
    C.nameInput = "";
    C.hintFlash = 0;
    if (C.loginTitle != null)
    {
      C.loginTitle.text = "PASSWORD";
      C.loginTitle.screenCenter(FlxAxes.X);
    }
    M_Screens.uiSound("scrollMenu", 1.0);
  }

  public function sendLogin(password:String):Void
  @:privateAccess
  {
    C.authBusy = true;
    C.authTime = 0;
    C.authGen = C.authGen + 1;
    var gen = C.authGen;
    hideKeyboard();
    M_Network.postJson(M_Network.serverUrl("/auth"), {protocol: C.PROTOCOL, name: C.pendingName, password: password}, function(res:Dynamic) {
      if (gen != C.authGen || !C.loginOpen) return;
      C.authBusy = false;
      if (res.ok == true)
      {
        M_Network.setName(res.name);
        M_Network.setToken(res.token);
        M_Network.disconnect(); // reconnect with the new login next time
        M_Screens.uiSound("confirmMenu", 1.0);
        closeLogin(true);
      }
      else
      {
        M_Screens.uiSound("cancelMenu", 1.0);
        showHintError(res.error == null ? "couldnt log in" : res.error);
        C.nameInput = "";
      }
    }, function() {
      if (gen != C.authGen || !C.loginOpen) return;
      C.authBusy = false;
      M_Screens.uiSound("cancelMenu", 1.0);
      showHintError(C.SERVER_DOWN);
    }, 80000);
  }

  public function submitLogin():Void
  @:privateAccess
  {
    var clean = M_Screens2.trimStr(C.nameInput);
    if (C.popupMode == "myname")
    {
      if (!M_Screens2.nameIsValid(clean))
      {
        M_Screens.uiSound("cancelMenu", 1.0);
        showHintError("3-16 letters, no spaces");
        return;
      }
      M_Screens.uiSound("confirmMenu", 1.0);
      closeLogin(false);
      M_Network.send({t: "change_name", newName: clean});
      if (C.profStatus != null) C.profStatus.text = "changing ur name...";
      return;
    }
    if (C.popupMode == "report")
    {
      M_Screens.uiSound("confirmMenu", 1.0);
      closeLogin(false);
      if (C.reportTarget != null)
      {
        var info = (C.screenName == "results" || (C.screenName == "chat" && C.chatGlobal)) ? M_Profile.matchInfoForReport() : "";
        M_Network.send({t: "report", name: C.reportTarget, reason: clean + (info != "" ? " (" + info + ")" : "")});
      }
      return;
    }
    if (C.popupMode == "oldpass" || C.popupMode == "newpass")
    {
      if (!passIsValid(C.nameInput))
      {
        M_Screens.uiSound("cancelMenu", 1.0);
        showHintError("needs at least " + C.PASS_MINLEN + " characters, no spaces");
        return;
      }
      M_Screens.uiSound("confirmMenu", 1.0);
      var typed = C.nameInput;
      closeLogin(false);
      if (C.popupMode == "oldpass")
      {
        C.oldPassTyped = typed;
        M_Screens2.openPopup("newpass", false);
      }
      else
      {
        C.pendingPass = {t: "change_pass", old: C.oldPassTyped, pass: typed};
        C.oldPassTyped = "";
        if (C.connected) M_Screens2.sendPendingPass();
        else M_Network.connect();
        if (C.noticeText != null) C.noticeText.text = "changing password...";
      }
      return;
    }
    if (C.popupMode == "chat" && C.screenName == "lobby")
    {
      closeLogin(false);
      if (clean != "") M_Network.send({t: "lobby_chat", text: clean});
      return;
    }
    if (C.popupMode == "chat")
    {
      // done typing: put it in the bar, SEND sends it (or enter sends right away)
      (C.chatDraft = clean);
      closeLogin(false);
      M_Chat.refreshDraft();
      if (clean != "") M_Chat.sendChat();
      return;
    }
    if (C.popupMode == "friend")
    {
      if (!M_Screens2.nameIsValid(clean))
      {
        M_Screens.uiSound("cancelMenu", 1.0);
        showHintError("thats not a valid name");
        return;
      }
      M_Screens.uiSound("confirmMenu", 1.0);
      closeLogin(false);
      M_Network.send({t: "friend_add", name: clean});
      M_Spectate.friendsStatus("sending a friend request to " + clean + "...");
      return;
    }
    if (["ban", "mute", "badge", "rating", "rename", "news", "blockmod", "timeout", "blockword"].indexOf(C.popupMode) >= 0)
    {
      if (!popupValid(C.nameInput))
      {
        M_Screens.uiSound("cancelMenu", 1.0);
        showHintError("check what u typed");
        return;
      }
      M_Screens.uiSound("confirmMenu", 1.0);
      var mode = C.popupMode;
      closeLogin(false);
      if (mode == "ban")
      {
        var sp = clean.indexOf(" ");
        var dur = sp > 0 ? clean.substr(0, sp) : clean;
        var reason = sp > 0 ? M_Screens2.trimStr(clean.substr(sp + 1)) : "";
        M_Network.send({t: "admin_ban", name: C.infoName, mins: M_Colors.parseDuration(dur), reason: reason});
      }
      else if (mode == "mute") M_Network.send({t: "admin_mute", name: C.infoName, mins: M_Colors.parseDuration(clean)});
      else if (mode == "badge") M_Network.send({t: "admin_badge", name: C.infoName, badge: clean});
      else if (mode == "rating") M_Network.send({t: "admin_setrating", name: C.infoName, rating: Std.parseInt(clean)});
      else if (mode == "rename") M_Network.send({t: "admin_rename", name: C.infoName, newName: clean});
      else if (mode == "news") M_Network.send({t: "admin_settings", news: clean});
      else if (mode == "blockmod") M_Network.send({t: "admin_settings", blockMod: clean});
      else if (mode == "blockword") M_Network.send({t: "admin_settings", blockWord: clean});
      else if (mode == "timeout")
      {
        var sp2 = clean.indexOf(" ");
        var dur2 = sp2 > 0 ? clean.substr(0, sp2) : clean;
        var why2 = sp2 > 0 ? M_Screens2.trimStr(clean.substr(sp2 + 1)) : "";
        var mins2 = M_Colors.parseDuration(dur2);
        M_Network.send({t: "admin_timeout", name: C.infoName, mins: mins2 > 0 ? mins2 : 10, reason: why2});
      }
      return;
    }
    if (C.popupMode == "dm")
    {
      if (clean.length == 0) return;
      M_Screens.uiSound("confirmMenu", 1.0);
      closeLogin(false);
      M_Network.send({t: "admin_dm", name: C.infoName, msg: clean});
      return;
    }
    if (C.popupMode == "announce")
    {
      if (clean.length == 0) return;
      M_Screens.uiSound("confirmMenu", 1.0);
      closeLogin(false);
      M_Network.send({t: "admin_announce", msg: clean});
      M_Owner.ownerStatus("sending announcement...");
      return;
    }
    if (C.popupMode == "search")
    {
      M_Screens.uiSound("confirmMenu", 1.0);
      C.ownerSearch = clean;
      closeLogin(false);
      C.ownerSel = 0;
      M_Owner.applyOwnerFilter(null);
      return;
    }
    if (C.popupMode == "code")
    {
      if (clean.length != 5)
      {
        M_Screens.uiSound("cancelMenu", 1.0);
        showHintError("codes are 5 characters");
        hideKeyboard();
        return;
      }
      M_Screens.uiSound("confirmMenu", 1.0);
      closeLogin(false);
      if (C.screenName == "lobbies") M_Lobbies.lbGo({join: clean});
      else M_Lobbies.joinRoom(clean);
      return;
    }
    if (C.popupMode == "server")
    {
      if (!popupValid(clean))
      {
        M_Screens.uiSound("cancelMenu", 1.0);
        showHintError("type the server address");
        hideKeyboard();
        return;
      }
      M_Network.setServer(clean);
      // new address = fresh connection next time
      M_Network.disconnect();
      M_Screens.uiSound("confirmMenu", 1.0);
      closeLogin(false);
      return;
    }
    if (C.authBusy) return;
    if (C.popupMode == "password")
    {
      if (!passIsValid(C.nameInput))
      {
        M_Screens.uiSound("cancelMenu", 1.0);
        if (C.nameInput.length < C.PASS_MINLEN) showHintError("password needs at least " + C.PASS_MINLEN + " characters");
        else showHintError("no spaces allowed");
        hideKeyboard();
        return;
      }
      sendLogin(C.nameInput);
      return;
    }
    if (!M_Screens2.nameIsValid(clean))
    {
      M_Screens.uiSound("cancelMenu", 1.0);
      if (clean.length < C.NAME_MINLEN) showHintError("name needs at least " + C.NAME_MINLEN + " characters");
      else showHintError("no spaces allowed");
      hideKeyboard();
      return;
    }
    goPasswordStep(clean);
  }

  public function updateLogin(elapsed:Float):Void
  @:privateAccess
  {
    C.cursorTime = C.cursorTime + (elapsed);
    if (C.authBusy) (C.authTime = C.authTime + (elapsed));
    if (C.hintFlash > 0) (C.hintFlash = C.hintFlash - (elapsed));

    var k = FlxG.keys.firstJustPressed();
    if (k == 13) (C.wantSubmit = true); // enter
    if (C.wantSubmit)
    {
      C.wantSubmit = false;
      submitLogin();
      return;
    }
    if (k == 27) // esc
    {
      M_Screens.uiSound("cancelMenu", 1.0);
      closeLogin(false);
      return;
    }
    if (k == 8 && !C.authBusy && !(FlxG.onMobile && C.keyFnOk)) // backspace (phones use keyFn when it works)
    {
      if (C.nameInput.length > 0) (C.nameInput = C.nameInput.substr(0, C.nameInput.length - 1));
    }
    else if (!C.textSeen && C.keyChars.length > 0)
    {
      // text events didnt fire (yet), type what the stage key event saw
      var got = C.keyChars;
      C.keyChars = "";
      C.lastBackupTyped = got;
      onTyped(got);
    }
    else if (!C.textSeen && C.keyChars.length == 0 && k > 0)
    {
      // last backup: read the keys ourselves (US layout, all symbols).
      // used whenever the other two paths gave nothing, even if their listeners registered fine
      var shift = FlxG.keys.anyPressed([16]);
      var ch = "";
      if (k >= 65 && k <= 90) ch = shift ? C.LETTERS.charAt(k - 65).toUpperCase() : C.LETTERS.charAt(k - 65);
      else if (k >= 48 && k <= 57) ch = shift ? ")!@#$%^&*(".charAt(k - 48) : C.DIGITS.charAt(k - 48);
      else if (k >= 96 && k <= 105) ch = C.DIGITS.charAt(k - 96);
      else if (k == 186) ch = shift ? ":" : ";";
      else if (k == 187) ch = shift ? "+" : "=";
      else if (k == 188) ch = shift ? "<" : ",";
      else if (k == 189) ch = shift ? "_" : "-";
      else if (k == 190) ch = shift ? ">" : ".";
      else if (k == 191) ch = shift ? "?" : "/";
      else if (k == 192) ch = shift ? "~" : "`";
      else if (k == 219) ch = shift ? "{" : "[";
      else if (k == 220) ch = shift ? "|" : "\\";
      else if (k == 221) ch = shift ? "}" : "]";
      else if (k == 222) ch = shift ? "\"" : "'";
      else if (k == 32) showHintError("no spaces allowed");
      if (ch.length > 0) onTyped(ch);
    }

    if (M_Screens.clicked(C.loginOk) || M_Screens.clicked(C.loginOkBox))
    {
      submitLogin();
      return;
    }
    // tapping the box brings the phone keyboard back if it got closed
    if (M_Screens.anyClick() && M_Screens.tapOver(C.loginPanel))
    {
      if (C.useTextEvents)
      {
        try
        {
          FlxG.stage.window.textInputEnabled = false;
          FlxG.stage.window.textInputEnabled = true;
        }
        catch (e:Dynamic) {}
      }
    }
    else if (M_Screens.anyClick())
    {
      M_Screens.uiSound("cancelMenu", 1.0);
      closeLogin(false);
      return;
    }
    refreshLogin();
  }

  // ---------- search: SEARCHING FOR PEOPLE

  public function buildSearch():Void
  @:privateAccess
  {
    C.matched = false;
    C.rings = [];
    C.ringTime = 0;

    var size = 460;
    for (i in 0...4)
    {
      var ring = new FlxSprite();
      ring.makeGraphic(size, size, 0x00000000, true);
      FlxSpriteUtil.drawCircle(ring, -1, -1, size / 2 - 12, 0x00000000, {thickness: 22, color: 0xFF66FFFF});
      ring.screenCenter();
      ring.y += 70;
      ring.antialiasing = true;
      C.onlineState.add(ring);
      C.rings.push(ring);
    }

    // blue box like the PLAY button + the FNF letters
    // the "SEARCHING FOR PEOPLE..." picture (the words are part of the picture)
    (C.banner = new FlxSprite());
    var haveSearching = M_Screens.safeLoad(C.banner, "online/searching");
    if (!haveSearching) M_Screens.safeLoad(C.banner, "online/searchbox");
    C.banner.antialiasing = true;
    C.banner.screenCenter();
    C.banner.y = 30;
    C.onlineState.add(C.banner);
    if (!haveSearching)
    {
      var searchWord = M_Screens.bigText(0, 0, "SEARCHING");
      searchWord.x = C.banner.x + (C.banner.width - searchWord.width) / 2;
      searchWord.y = C.banner.y + (C.banner.height - searchWord.height) / 2;
      C.onlineState.add(searchWord);
    }


    M_Screens.addBackButton();

    C.statusText = M_Screens.makeText(FlxG.height - 80, "connecting...", 30);
    C.onlineState.add(C.statusText);

    C.searchTime = 0;
    C.discordBtn = M_Screens.makeDiscordButton();
    C.discordBtn.visible = false;
    C.onlineState.add(C.discordBtn);
    C.discordHint = new FlxText(C.discordBtn.x, C.discordBtn.y - 44, 0, "Can't find anyone? Join our Discord!", 26);
    C.discordHint.setFormat(M_Screens.digitFont(), 26, 0xFFFFFFFF, "left", FlxTextBorderStyle.OUTLINE, 0xFF000000);
    C.discordHint.borderSize = 2;
    C.discordHint.visible = false;
    C.onlineState.add(C.discordHint);

    if (C.connected) M_Network.send(M_Chat.queueMsg());
    else M_Network.connect();
  }

  public function updateSearch(elapsed:Float):Void
  @:privateAccess
  {
    if (!C.matched && C.connected)
    {
      C.searchTime = C.searchTime + (elapsed);
      if (C.searchTime >= C.DISCORD_HINT_AFTER && !C.discordBtn.visible)
      {
        C.discordBtn.visible = true;
        C.discordHint.visible = true;
        C.discordBtn.alpha = 0;
        C.discordHint.alpha = 0;
        FlxTween.tween(C.discordBtn, {alpha: 1}, 0.5);
        FlxTween.tween(C.discordHint, {alpha: 1}, 0.5);
      }
    }
    if (C.discordBtn != null && C.discordBtn.visible && M_Screens.clicked(C.discordBtn))
    {
      M_Screens.openDiscord();
      return;
    }
    if (!C.matched)
    {
      C.ringTime = C.ringTime + (elapsed);
      for (i in 0...C.rings.length)
      {
        var t = ((C.ringTime / 2.0) + i / C.rings.length) % 1.0;
        var s = 0.15 + t * 0.85;
        C.rings[i].scale.set(s, s);
        C.rings[i].alpha = t < 0.15 ? t / 0.15 : 1 - (t - 0.15) / 0.85;
      }
    }

    if (M_Screens.backPressed())
    {
      M_Screens.uiSound("cancelMenu", 1.0);
      M_Network.send({t: C.matched ? "leave" : "cancel"});
      M_Network.disconnect();
      C.inMatch = false;
      C.matched = false;
      M_Network.goScreen("menu");
      return;
    }

    if (!C.matched && !C.connected && !C.connecting && (M_Screens.keyAccept() || (M_Screens.anyClick() && !M_Screens.tapOver(C.backBtn) && !(C.discordBtn != null && C.discordBtn.visible && M_Screens.tapOver(C.discordBtn)))))
    {
      C.statusText.text = "connecting...";
      M_Network.connect();
    }
  }

  public function onMatched(msg:Dynamic):Void
  @:privateAccess
  {
    if ((C.screenName != "search" && C.screenName != "private" && C.screenName != "lobby") || C.matched) return;
    C.matched = true;
    // the lobby screen has no status line, so make one (it was null and broke the match)
    if (C.statusText == null) (C.statusText = M_Screens.makeText(FlxG.height - 80, "", 30));
    C.privateAction = null;
    C.match = {
      room: msg.room,
      song: msg.song,
      side: msg.side,
      opponent: msg.opponent,
      bestOf: msg.bestOf == 1 ? 1 : 3,
      common: msg.common != null ? msg.common : [],
      modsOnly: msg.modsOnly == true
    };
    C.filteredFreeplay = null;
    M_Profile.partyStart(msg);
    C.oppChar = null;
    M_Screens2.loadEq();
    if (!C.party) M_Network.relay({type: "char", id: M_Screens2.matchChar()});
    C.oppProfile = msg.opp;
    C.matchRules = msg.rules;
    C.suddenDead = false;
    C.matchRanked = msg.ranked == true;
    C.lastRound = null;
    C.rankLine = "";

    M_Screens.uiSound("confirmMenu", 1.0);
    if (C.screenName == "search")
    {
      for (r in C.rings) FlxTween.tween(r, {alpha: 0}, 0.3);
      if (C.banner != null) FlxTween.tween(C.banner, {alpha: 0}, 0.3);
    }
    for (p in C.privateParts) p.visible = false;
    M_Colors.hideRuleToggles();
    if (C.startRoomBtn != null) C.startRoomBtn.visible = false;
    if (C.codeText != null) C.codeText.visible = false;
    if (C.copyCodeBtn != null) C.copyCodeBtn.visible = false;
    C.lobbyCode = null;

    // cover whatever was on screen (rings, room code...)
    var cover = new FlxSprite(0, 0);
    cover.makeGraphic(FlxG.width, FlxG.height, 0xF014172A);
    C.onlineState.add(cover);
    if (C.statusText != null)
    {
      C.onlineState.remove(C.statusText, true);
      C.onlineState.add(C.statusText);
    }

    var foundBox = M_Screens.styledBox(560, 100, C.COL_GREEN, 8);
    foundBox.screenCenter(FlxAxes.X);
    foundBox.y = 18;
    C.onlineState.add(foundBox);
    var found = M_Screens.bigText(0, 0, "FOUND");
    found.x = foundBox.x + (foundBox.width - found.width) / 2;
    found.y = foundBox.y + (foundBox.height - found.height) / 2;
    C.onlineState.add(found);

    var commonN:Int = C.match.common != null ? C.match.common.length : 0;
    var mode = M_Screens.makeText(128, C.party ? (Reflect.field(msg, "private") == true ? "PRIVATE " : "") + C.partyN + " PLAYER PARTY  |  take turns singing, best accuracy wins" : (C.matchRanked ? "RANKED  |  " : "PRIVATE  |  ") + M_Chat.modeLabel().toLowerCase() + (C.matchRanked ? "" : " (no rank)")
      + (commonN > 0 || C.match.modsOnly == true ? "  |  " + commonN + (commonN == 1 ? " mod" : " mods") + " in common" : ""), 26);
    mode.color = C.matchRanked ? 0xFFFFD84A : 0xFFAAAAAA;
    C.onlineState.add(mode);

    // everyone in frames
    var people:Array<Dynamic> = []; // {pfp, name, sub}
    if (C.party)
    {
      var profs:Array<Dynamic> = msg.profiles;
      for (i in 0...C.partyN)
      {
        var pr = profs != null && i < profs.length ? profs[i] : null;
        people.push({pfp: i == C.mySlot ? M_Profile.myPfp() : M_Screens.pfpOfProfile(pr), name: i == C.mySlot ? "YOU" : C.partyNames[i] + M_Chat.badgeTag(pr), sub: pr != null ? "" + pr.rank + " " + pr.rating : ""});
      }
    }
    else
    {
      var me:Dynamic = msg.me;
      people.push({pfp: M_Profile.myPfp(), name: "YOU", sub: me != null ? "" + me.rank + " " + me.rating : ""});
      var isOwnerOpp = C.oppProfile != null && C.oppProfile.owner == true;
      people.push({pfp: M_Screens.pfpOfProfile(C.oppProfile), name: C.match.opponent + (isOwnerOpp ? " [OWNER]" : "") + M_Chat.badgeTag(C.oppProfile), sub: C.oppProfile != null ? M_Chat.profileLine(C.oppProfile) : ""});
    }
    var size:Float = people.length > 2 ? 170 : 210;
    var gap:Float = people.length > 2 ? 90 : 260;
    var totalW = people.length * size + (people.length - 1) * gap;
    var fx = (FlxG.width - totalW) / 2;
    for (i in 0...people.length)
    {
      var pp = people[i];
      M_Screens.pfpCard(fx + i * (size + gap), 185, size, pp.pfp, pp.name, pp.sub);
    }
    if (!C.party)
    {
      var vs = M_Screens.bigText(0, 0, "VS");
      vs.x = FlxG.width / 2 - vs.width / 2;
      vs.y = 185 + size / 2 - vs.height / 2;
      C.onlineState.add(vs);
    }

    C.matchActive = true;
    C.pick = null;
    C.rematchOpp = false;
    C.rematchMe = false;
    C.statusText.text = C.match.side == "bf" ? "u pick the song" : C.match.opponent + " picks the song";

    var myState = C.onlineState;
    M_Network.later(1.8, function(t:Dynamic) {
      if (FlxG.state != myState || !C.matched || C.inMatch) return;
      if (C.match.side == "bf")
      {
        M_Songs.goPick();
      }
      else
      {
        C.waitText0 = C.match.opponent + " is picking a song...";
        M_Network.goScreen("wait");
      }
    });
  }

  /** the instrumental that belongs to this version of the song ("" = the normal one), same as freeplay does */
  public function instrumentalFor(song:Dynamic, p:Dynamic):String
  @:privateAccess
  {
    try
    {
      var id = song.getBaseInstrumentalId(p.diff, p.variation);
      if (id != null) return "" + id;
    }
    catch (e:Dynamic)
    {
      trace("FNFOnline: couldnt find the instrumental: " + e);
    }
    return "";
  }

  /** point the game at the folder holding this stages art (week7 etc), or the background can be missing */
  public function useStageFolder(song:Dynamic, p:Dynamic):Void
  @:privateAccess
  {
    try
    {
      var chart = song.getDifficulty(p.diff, p.variation);
      if (chart == null || chart.stage == null) return;
      var regClass:Dynamic = Type.resolveClass("funkin.data.stage.StageRegistry");
      var pathsClass:Dynamic = Type.resolveClass("funkin.Paths");
      var reg:Dynamic = Reflect.getProperty(regClass, "instance");
      var stageEntry:Dynamic = Reflect.callMethod(reg, Reflect.field(reg, "fetchEntry"), [chart.stage]);
      if (stageEntry == null) return;
      var data:Dynamic = Reflect.field(stageEntry, "_data");
      var folder:Dynamic = Reflect.field(data, "directory");
      if (folder == null) folder = "shared";
      Reflect.callMethod(pathsClass, Reflect.field(pathsClass, "setCurrentLevel"), [folder]);
    }
    catch (e:Dynamic)
    {
      trace("FNFOnline: couldnt set the stage folder: " + e);
    }
  }

  public function startSong():Void
  @:privateAccess
  {
    var song = M_Songs.findSong(C.pick);
    if (song == null)
    {
      M_Songs.waitStatus("couldnt load " + C.pick.song + "\npress ESC");
      return;
    }
    M_Screens2.putPickedCharsInChart(song);

    // reset everything for the new match
    (C.inMatch = true);
    C.swapped = !C.party && C.match.side == "dad";
    if (C.party)
    {
      M_Profile.partyResetSong();
      C.partySending = false;
    }
    C.setupDone = false;
    C.localReady = false;
    C.wantReady = false;
    C.readyWait = 0;
    C.countdownCalls = 0;
    C.opponentReady = false;
    C.allowedToStart = false;
    C.startPending = false;
    C.goingToResults = false;
    C.sendTimer = 0;
    C.opponentScore = 0;
    C.opponentMisses = 0;
    C.opponentAcc = "100";
    C.opponentCombo = 0;
    C.lastRound = null;
    C.nextRoundTime = -1;
    C.rankLine = "";
    C.opponentFinished = false;
    C.opponentLeft = false;
    if (C.party) M_Profile.partyRecalc();
    C.vsText = null;
    C.waitText = null;
    C.remoteNotes = [];
    C.oppMuted = false;
    C.shownShare = 1.0;
    C.leaveAsk = false;

    M_Screens.killHomeTweens();
    C.busy = true;
    C.onlineState = null;
    C.screenName = "";
    C.launchParams = {
      targetSong: song,
      targetDifficulty: C.pick.diff,
      targetVariation: C.pick.variation,
      targetInstrumental: instrumentalFor(song, C.pick), // without this ERECT etc play the default inst
      practiceMode: true // no game over online, score decides who wins
    };
    useStageFolder(song, C.pick);
    C.launchTime = 0;
    C.launchErr = "";
    C.launchFrom = FlxG.state;
    if (!launchSong(false)) launchFailed();
  }

  /** tries every way to open PlayState, true if one of them didnt error right away */
  public function launchSong(skipLoading:Bool):Bool
  @:privateAccess
  {
    var params = C.launchParams;
    if (params == null) return false;
    if (!skipLoading)
    {
      // 1) current game: Transition.openPlayState (LoadingState.loadPlayState is gone in 0.8.x)
      // everything is looked up by NAME at runtime on purpose: a normal import of a class that moved
      // or doesnt exist breaks the whole mod ("Could not import ...")
      var tr:Dynamic = null;
      try
      {
        tr = Type.resolveClass("funkin.ui.transition.Transition");
      }
      catch (e:Dynamic) {}
      var openFn:Dynamic = null;
      if (tr != null)
      {
        try
        {
          openFn = Reflect.field(tr, "openPlayState");
        }
        catch (e:Dynamic) {}
      }
      if (openFn != null)
      {
        try
        {
          // no transition type given = plain black screen, the loading itself still happens
          Reflect.callMethod(tr, openFn, [params, {shouldStopMusic: true}, false]);
          return true;
        }
        catch (e:Dynamic)
        {
          C.launchErr = Std.string(e);
          return false;
        }
      }
      // 2) older games: LoadingState.loadPlayState (the class moved between versions, try both places)
      var ls:Dynamic = null;
      for (cn in ["funkin.ui.transition.loading.LoadingState", "funkin.ui.transition.LoadingState"])
      {
        try
        {
          var c = Type.resolveClass(cn);
          if (c != null && Reflect.field(c, "loadPlayState") != null)
          {
            ls = c;
            break;
          }
        }
        catch (e:Dynamic) {}
      }
      if (ls != null)
      {
        try
        {
          ls.loadPlayState(params, true);
          return true;
        }
        catch (e:Dynamic)
        {
          // the loading screen exists but the song itself is broken (missing files etc)
          // going straight to PlayState would just crash the game, so stop here
          (C.launchErr = Std.string(e));
          return false;
        }
      }
    }
    // straight to PlayState, it loads the song itself (just slower)
    try
    {
      if (FlxG.sound.music != null) FlxG.sound.music.stop();
    }
    catch (e:Dynamic) {}
    // what the loading screen normally does: load the charts (no charts = "error retrieving note data")
    try
    {
      params.targetSong.cacheCharts(true);
    }
    catch (e:Dynamic) {}
    try
    {
      FlxG.switchState(function() {
        try
        {
          return new PlayState(params);
        }
        catch (e:Dynamic)
        {
          // dont crash the whole game, back to the online menu
          (C.launchErr = Std.string(e));
          return crashFallbackState();
        }
      });
      return true;
    }
    catch (e:Dynamic)
    {
      if (C.launchErr == "") (C.launchErr = Std.string(e));
    }
    return false;
  }

  public function inPlayState():Bool
  @:privateAccess
  {
    try
    {
      return Std.isOfType(FlxG.state, PlayState) || Std.isOfType(FlxG.state.subState, PlayState);
    }
    catch (e:Dynamic) {}
    return false;
  }

  /** watchdog: if the song never opened, try the other way, then give up instead of getting stuck */
  public function updateLaunch(elapsed:Float):Void
  @:privateAccess
  {
    if (C.launchTime < 0) return;
    // the game left the screen we launched from = the loading screen or the song took over, done
    if (inPlayState() || (C.launchFrom != null && FlxG.state != C.launchFrom))
    {
      C.launchTime = -1;
      C.launchParams = null;
      C.launchFrom = null;
      return;
    }
    C.launchTime = C.launchTime + (elapsed);
    if (C.launchTime < C.LAUNCH_WAIT) return;
    // nothing happened at all for a long time: give up instead of being stuck forever
    launchFailed();
  }

  /** used when making a screen errors: leave the match and show the error on the online menu */
  public function crashFallbackState():Dynamic
  @:privateAccess
  {
    C.launchTime = -1;
    C.launchParams = null;
    try
    {
      M_Network.relay({type: "pick_no"});
      M_Stickers.leaveMatch();
    }
    catch (e2:Dynamic) {}
    C.noticeMsg = "couldnt start the song, sorry" + (C.launchErr != "" ? "\n(" + C.launchErr.substr(0, 80) + ")" : "");
    return M_Network.makeOnlineState("menu");
  }

  public function launchFailed():Void
  @:privateAccess
  {
    C.launchTime = -1;
    C.launchParams = null;
    C.inMatch = false;
    trace("FNFOnline: couldnt start the song: " + C.launchErr);
    M_Network.relay({type: "pick_no"});
    M_Stickers.leaveMatch();
    C.noticeMsg = "couldnt start the song, sorry" + (C.launchErr != "" ? "\n(" + C.launchErr.substr(0, 80) + ")" : "");
    C.busy = false;
    M_Network.goScreen("menu");
  }
}
