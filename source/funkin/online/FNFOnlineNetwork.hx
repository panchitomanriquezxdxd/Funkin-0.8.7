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

// NETWORK
// talking to the server + the basic stuff everything else uses.
//
// HOST (top) = the server link. change it if u move to a new render.
// connect() / send() / relay() = how stuff gets sent. relay = straight to ur opponent
// onMessage() = everything the server sends comes in here, find the "t ==" part u want
// onRelay() = stuff ur opponent sends (picks, scores, stickers, emotes...)
// goScreen("name") = switch to another online screen
// addMenuButton() = the ONLINE button on the main menu
// patchTitleLogo() = puts our logo on the title screen
//
// sections in here: save, network, title, mainmenu

class FNFOnlineNetwork
{
  public function new() {}

  // links to the main file (C = all the shared variables) and the other parts
  public var C:FNFOnline = null;
  public var M_Chat:FNFOnlineChat = null;
  public var M_Colors:FNFOnlineColors = null;
  public var M_Lobbies:FNFOnlineLobbies = null;
  public var M_Owner:FNFOnlineOwner = null;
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
    M_Chat = C.M_Chat;
    M_Colors = C.M_Colors;
    M_Lobbies = C.M_Lobbies;
    M_Owner = C.M_Owner;
    M_Profile = C.M_Profile;
    M_Screens = C.M_Screens;
    M_Screens2 = C.M_Screens2;
    M_Screens3 = C.M_Screens3;
    M_Songs = C.M_Songs;
    M_Spectate = C.M_Spectate;
    M_Stickers = C.M_Stickers;
  }


  // ------------------------------------------------------------------ save

  public function getName():String
  @:privateAccess
  {
    if (C.save == null)
    {
      C.save = new FlxSave();
      C.save.bind("fnfonline", "fnfonline");
    }
    var n = C.save.data.username;
    if (n == null) return "";
    return n;
  }

  /** server address players typed in game, or HOST if they never changed it */
  public function getServer():String
  @:privateAccess
  {
    getName();
    return C.HOST; // always the official server now, no way to change it in game
  }

  public function setServer(a:String):Void
  @:privateAccess
  {
    getName();
    C.save.data.server2 = a;
    C.save.flush();
  }

  public function serverUrl(path:String):String
  @:privateAccess
  {
    var a = getServer();
    if (a.indexOf("://") < 0) a = "http://" + a;
    while (a.length > 0 && a.charAt(a.length - 1) == "/") a = a.substr(0, a.length - 1);
    return a + path;
  }

  public function pollUrl():String
  @:privateAccess
  {
    return serverUrl("/poll");
  }

  // login token from the server (the password itself is never saved)
  public function getToken():String
  @:privateAccess
  {
    getName();
    var t = C.save.data.token3;
    return t == null ? "" : t;
  }

  public function setToken(t:String):Void
  @:privateAccess
  {
    getName();
    C.save.data.token3 = t;
    C.save.flush();
  }

  public function isLoggedIn():Bool
  @:privateAccess
  {
    return M_Screens2.nameIsValid(getName()) && getToken().length > 0;
  }

  public function setName(n:String):Void
  @:privateAccess
  {
    getName();
    C.save.data.username = n;
    C.save.flush();
  }

  // ------------------------------------------------------------------ network

  public function connect():Void
  @:privateAccess
  {
    if (C.connected || C.connecting) return;
    C.netGen = C.netGen + 1;
    C.connecting = true;
    C.connectTimer = 0;
    C.wakeShown = false;
    C.serverDown = false;
    C.failCount = 0;
    C.retryAt = -1;
    C.sid = null;
    C.polling = false;
    C.outbox = [{t: "hello", protocol: C.PROTOCOL, name: getName(), token: getToken(), device: M_Chat.getDevice()}];
    doPoll();
  }

  public function send(msg:Dynamic):Void
  @:privateAccess
  {
    if (!C.connected && !C.connecting) return;
    // only the newest score matters: drop an older one that hasnt left yet
    if (isScore(msg))
    {
      var i = C.outbox.length;
      while (--i >= 0)
        if (isScore(C.outbox[i])) C.outbox.splice(i, 1);
    }
    C.outbox.push(msg);
    C.pollSoon = true;
  }

  public function isScore(msg:Dynamic):Bool
  {
    return msg != null && msg.t == "relay" && msg.data != null && msg.data.type == "score";
  }

  public function relay(data:Dynamic):Void
  @:privateAccess
  {
    send({t: "relay", data: data});
  }

  public function postJson(url:String, body:Dynamic, onDone:Dynamic->Void, onFail:Void->Void, timeoutMs:Int):Void
  @:privateAccess
  {
    var loader = new URLLoader();
    var req = new URLRequest(url);
    req.method = "POST";
    req.contentType = "application/json";
    req.data = Json.stringify(body);
    try
    {
      req.idleTimeout = timeoutMs;
    }
    catch (e:Dynamic) {}
    loader.addEventListener("complete", function(e:Dynamic) {
      var res:Dynamic = null;
      try
      {
        res = Json.parse(loader.data);
      }
      catch (err:Dynamic)
      {
        res = null;
      }
      if (res == null)
      {
        if (onFail != null) onFail();
      }
      else if (onDone != null) onDone(res);
    });
    loader.addEventListener("ioError", function(e:Dynamic) {
      if (onFail != null) onFail();
    });
    loader.addEventListener("securityError", function(e:Dynamic) {
      if (onFail != null) onFail();
    });
    try
    {
      loader.load(req);
    }
    catch (e:Dynamic)
    {
      if (onFail != null) onFail();
    }
  }

  public function doPoll():Void
  @:privateAccess
  {
    if (C.polling) return;
    C.polling = true;
    C.pollSoon = false;
    C.pollTimer = 0;
    var gen = C.netGen;
    var sending = C.outbox;
    C.outbox = [];
    // first contact gets a long timeout so a sleeping free server can wake up
    var timeout = C.connecting ? 80000 : 10000;
    var startedAt = C.connectTimer;
    var sentAt = FlxG.game.ticks;
    C.lastPollMs = Std.int(sentAt);
    postJson(pollUrl(), {sid: C.sid, out: sending}, function(res:Dynamic) {
      if (gen != C.netGen) return;
      C.polling = false;
      C.failCount = 0;
      if (C.reconnecting)
      {
        C.reconnecting = false;
        showReconnecting();
      }
      if (res.sid != null) (C.sid = res.sid);
      C.lastPing = Std.int(FlxG.game.ticks - sentAt);
      if (res.now != null)
      {
        C.serverClockMs = res.now;
        C.serverClockAge = 0;
      }
      if (C.connecting && C.sid != null)
      {
        C.connecting = false;
        C.connected = true;
      }
      var inbox:Array<Dynamic> = res.msgs;
      if (inbox != null)
      {
        for (m in inbox)
        {
          if (gen != C.netGen) return;
          onMessage(m);
        }
      }
      if (gen == C.netGen && res.error == "bad_session")
      {
        if ((C.screenName == "private" || C.screenName == "lobby" || C.screenName == "lobbies") && !C.matched)
        {
          // game was paused / phone in the background too long, just reconnect
          disconnect();
          connect();
        }
        else onLost();
      }
      else if (gen == C.netGen && C.connecting && C.sid == null) disconnect(); // server said no (outdated etc), keep its error text
    }, function() {
      if (gen != C.netGen) return;
      C.polling = false;
      C.failCount = C.failCount + 1;
      if (C.connecting)
      {
        // local/wifi server (http) failing fast = its just off
        // online host (https) or slow fail = probably a free server waking up, keep trying
        var isOnlineHost = pollUrl().indexOf("https") == 0;
        var fastFail = C.connectTimer - startedAt < 8;
        if (C.connectTimer > C.CONNECT_TIMEOUT || (fastFail && !isOnlineHost)) onLost();
        else
        {
          C.outbox = sending.concat(C.outbox);
          C.retryAt = C.connectTimer + 2;
        }
        return;
      }
      // one hiccup is fine. in a match keep trying for a while (wifi drop), the server keeps ur spot ~90 sec
      var limit = C.matchActive ? C.RECONNECT_TRIES : 3;
      if (C.failCount >= limit)
      {
        C.reconnecting = false;
        onLost();
      }
      else
      {
        // put the messages back so they go next time
        C.outbox = sending.concat(C.outbox);
        if (C.failCount >= 2 && C.matchActive)
        {
          C.reconnecting = true;
          C.pollTimer = -3; // wait a bit between tries
          showReconnecting();
        }
        else (C.pollSoon = true);
      }
    }, timeout);
  }

  /** runs every frame from onUpdate, keeps asking the server for new messages */
  public function updateNet(elapsed:Float):Void
  @:privateAccess
  {
    if (C.connecting)
    {
      C.connectTimer = C.connectTimer + (elapsed);
      if (!C.wakeShown && C.connectTimer > 4)
      {
        C.wakeShown = true;
        if (C.screenName == "search" && C.statusText != null && !C.matched) C.statusText.text = "waking up the server...\nthis can take up to a minute";
      }
      if (C.connectTimer > C.CONNECT_TIMEOUT) onLost();
      else if (!C.polling && C.retryAt >= 0 && C.connectTimer >= C.retryAt)
      {
        C.retryAt = -1;
        doPoll();
      }
      return;
    }
    if (!C.connected || C.polling) return;
    C.pollTimer = C.pollTimer + (elapsed);
    var interval = C.inMatch ? 0.35 : (C.matchActive ? 0.4 : 1.0);
    // while reconnecting, new messages (note hits) must not skip the wait and burn through the retries
    var urgent = C.pollSoon && !C.reconnecting;
    if (urgent && C.matchActive && FlxG.game.ticks - C.lastPollMs < C.MATCH_MIN_GAP_MS) urgent = false;
    if (urgent || C.pollTimer >= interval) doPoll();
  }

  /** "reconnecting..." on whatever screen ur on */
  public function showReconnecting():Void
  @:privateAccess
  {
    try
    {
      if (C.inMatch) M_Owner.refreshVs();
      else if (C.screenName == "wait" && C.waitLabel != null && C.reconnecting) C.waitLabel.text = "connection lost, reconnecting...";
    }
    catch (e:Dynamic) {}
  }

  public function disconnect():Void
  @:privateAccess
  {
    // send whatever is left (leave, cancel) plus a goodbye, dont wait for the answer
    if (C.connected && C.sid != null)
    {
      var last = C.outbox;
      last.push({t: "bye"});
      postJson(pollUrl(), {sid: C.sid, out: last}, null, null, 5000);
    }
    C.netGen = C.netGen + 1;
    C.sid = null;
    C.connected = false;
    C.connecting = false;
    C.polling = false;
    C.outbox = [];
  }

  public function onLost():Void
  @:privateAccess
  {
    disconnect();
    C.serverDown = true;
    if (C.inMatch)
    {
      M_Owner.refreshVs();
      if (C.waitText != null)
      {
        C.waitText.text = C.SERVER_DOWN;
        C.waitText.visible = true;
        // dont block the screen the whole song
        var w = C.waitText;
        later(4, function(t:Dynamic) {
          if (w == C.waitText && C.allowedToStart) w.visible = false;
        });
      }
      if (!C.allowedToStart && C.localReady) (C.startPending = true);
      return;
    }
    if (C.screenName == "search" && C.statusText != null && !C.matched)
    {
      C.statusText.text = C.SERVER_DOWN + "\npress ENTER or click to try again";
    }
    if (C.screenName == "wait") M_Songs.waitStatus(C.SERVER_DOWN + "\npress ESC / back to leave");
  }

  public function onMessage(msg:Dynamic):Void
  @:privateAccess
  {
    var t = msg.t;
    if (t == "tokens")
    {
      M_Screens2.setTokens(msg.n);
      if (C.screenName == "shop") M_Screens2.refreshShopRows();
      return;
    }
    if (t == "chars")
    {
      M_Screens2.setChars(msg);
      return;
    }
    if (t == "loads")
    {
      M_Screens2.setLoads(msg);
      return;
    }
    if (t == "emotes")
    {
      M_Screens2.setEmotes(msg);
      return;
    }
    if (t == "shop_msg")
    {
      if (msg.ok == true) M_Screens.uiSound("confirmMenu", 1.0);
      M_Screens2.shopSay("" + msg.msg);
      return;
    }
    if (t == "welcome")
    {
      if (msg.name != null) (C.myServerName = "" + msg.name);
      C.amOwner = msg.owner == true;
      if (msg.tokens != null) M_Screens2.setTokens(msg.tokens);
      if (msg.chars != null) M_Screens2.setChars(msg.chars);
      if (msg.loads != null) M_Screens2.setLoads(msg.loads);
      if (msg.emotes != null) M_Screens2.setEmotes(msg.emotes);
      M_Screens.refreshUser();
      // upload again on every connect: a free host (Render) forgets files when it restarts
      (C.pfpUploadedAs = "");
      if (M_Profile.myPfp() == "custom") M_Profile.uploadCustomPfp();
      if (C.screenName == "search" && !C.matched)
      {
        if (C.statusText != null) C.statusText.text = "connected as " + msg.name + ", finding someone...";
        send(M_Chat.queueMsg());
      }
      else if (C.screenName == "private" && C.myRoomCode != null && !C.matched)
      {
        send({t: "create_room", code: C.myRoomCode, rules: C.roomRules}); // got reconnected, keep the same code
      }
      else if (C.screenName == "private" && C.lobbyCode != null && !C.matched)
      {
        send({t: "join_room", code: C.lobbyCode}); // got reconnected, get back in the room
      }
      else if (C.screenName == "private" && C.privateAction != null)
      {
        send(C.privateAction);
      }
      else if (C.screenName == "lobby" && !C.matched)
      {
        M_Lobbies.lbSendIntent();
      }
      else if (C.screenName == "lobbies")
      {
        M_Lobbies.lbRequestList();
      }
      else if (C.screenName == "friends")
      {
        send({t: "friends_list"});
        send({t: "friend_requests"});
      }
      if (C.pendingPass != null) M_Screens2.sendPendingPass();
      else if (C.screenName == "chat" && C.chatWith != null)
      {
        send(C.chatGlobal ? M_Chat.gchatJoinMsg() : {t: "chat_history", with: C.chatWith});
      }
      else if (C.screenName == "profile")
      {
        send({t: "profile_get"});
      }
      else if (C.screenName == "spec" && C.specTarget != null)
      {
        send({t: "spectate", name: C.specTarget});
      }
      else if (C.screenName == "owner")
      {
        send({t: "admin_list"});
      }
    }
    else if (t == "kicked")
    {
      M_Owner.gotKicked(msg.msg);
    }
    else if (t == "timed_out")
    {
      // the owner timed u out: stop what ur doing (u stay logged in)
      if (C.matchActive || C.inMatch || C.matched || C.screenName == "search" || C.screenName == "private" || C.screenName == "lobby")
      {
        C.matchActive = false;
        C.inMatch = false;
        C.matched = false;
        C.pick = null;
        C.goingToResults = false;
        C.noticeMsg = "" + msg.msg;
        M_Screens.uiSound("cancelMenu", 1.0);
        goScreen("menu");
      }
      else if (C.onlineState != null && FlxG.state == C.onlineState) M_Chat.putToast("" + msg.msg);
    }
    else if (t == "announce")
    {
      M_Spectate.showAnnouncement("" + msg.msg, "" + msg.id);
    }
    else if (t == "invited")
    {
      M_Spectate.showInvite("" + msg.from, "" + msg.code);
    }
    else if (t == "invite_sent")
    {
      if (C.screenName == "private" && C.statusText != null && !C.matched) C.statusText.text = "invited " + msg.to + "! waiting for them to join...\n(code: " + C.myRoomCode + ")";
    }
    else if (t == "friends")
    {
      M_Spectate.friendsGotList(msg.list, msg.requests);
    }
    else if (t == "lobby")
    {
      if (C.screenName == "lobby") M_Lobbies.gotLobbyUpdate(msg);
      else M_Lobbies.gotLobby(msg);
    }
    else if (t == "lobby_closed")
    {
      if (C.screenName == "lobby" && !C.matched) M_Lobbies.lbLeave("" + msg.msg);
      else M_Lobbies.lobbyClosed(msg);
    }
    else if (t == "lobbies")
    {
      if (C.screenName == "lobbies") M_Lobbies.gotLobbies(msg);
    }
    else if (t == "lobby_chat")
    {
      M_Lobbies.gotLobbyChat(msg);
    }
    else if (t == "party_left")
    {
      M_Profile.partyGotLeft(msg);
    }
    else if (t == "pick_blocked")
    {
      // the owner blocked that mod online: pick something else
      if (C.match != null && C.match.side == "bf")
      {
        C.pick = null;
        C.pickNote = msg.name + " is blocked online. pick another song!";
        C.pickNoteTime = 6;
        M_Screens.uiSound("cancelMenu", 1.0);
        M_Songs.goPick();
      }
    }
    else if (t == "friend_requests")
    {
      M_Spectate.requestsGotList(msg.list);
    }
    else if (t == "friend_request")
    {
      C.requestCount = C.requestCount + 1;
      if (C.onlineState != null && FlxG.state == C.onlineState)
      {
        M_Spectate.showInvite("" + msg.from, null, "friend");
        if (!C.inviteOpen || C.invKind != "friend") M_Chat.putToast(msg.from + " wants to be ur friend! (FRIENDS > REQUESTS)");
      }
      if (C.screenName == "friends" && C.connected) send({t: "friend_requests"});
    }
    else if (t == "pass_result")
    {
      if (C.noticeText != null) C.noticeText.text = "" + msg.msg;
      if (C.onlineState != null && FlxG.state == C.onlineState) M_Chat.putToast("" + msg.msg);
      FunkinSound.playOnce(Paths.sound(msg.ok == true ? "confirmMenu" : "cancelMenu"));
    }
    else if (t == "chat_history" || t == "gchat_history")
    {
      M_Chat.chatGotHistory(msg);
    }
    else if (t == "gchat_msg")
    {
      if ((msg.lang == null ? "en" : "" + msg.lang) == C.CHAT_LANGS[M_Chat.chatLangIndex()]) M_Chat.globalGotMessage(msg.msg);
    }
    else if (t == "profile")
    {
      M_Colors.gotProfile(msg);
    }
    else if (t == "name_result")
    {
      M_Colors.gotNameResult(msg);
    }
    else if (t == "chat_msg")
    {
      M_Chat.chatGotMessage(msg.msg);
    }
    else if (t == "friend_msg")
    {
      M_Spectate.friendsStatus("" + msg.msg);
      if (C.screenName != "friends" && C.onlineState != null && FlxG.state == C.onlineState) M_Chat.putToast("" + msg.msg);
    }
    else if (t == "round")
    {
      M_Chat.gotRound(msg);
    }
    else if (t == "rank_update")
    {
      M_Chat.gotRankUpdate(msg);
    }
    else if (t == "spec_start" || t == "spec" || t == "spec_round" || t == "spec_end")
    {
      M_Spectate.onSpecMessage(msg);
    }
    else if (t == "room_created")
    {
      if (C.screenName == "lobby")
      {
        C.myRoomCode = "" + msg.code;
        C.lbIsHost = true;
      }
      else M_Lobbies.roomCreated(msg.code);
    }
    else if (t == "admin_list")
    {
      M_Owner.ownerGotList(msg);
    }
    else if (t == "admin_done")
    {
      M_Owner.ownerStatus(msg.msg);
      M_Owner.ownerAddLog(msg.msg);
      if (C.screenName == "oserver")
      {
        M_Colors.osSay("" + msg.msg);
        M_Colors.osRefresh();
      }
      if (C.infoOpen)
      {
        C.infoExtra = "" + msg.msg;
        if (C.infoName != null) send({t: "admin_info", name: C.infoName});
      }
      send({t: "admin_list"});
    }
    else if (t == "admin_info")
    {
      M_Colors.gotInfo(msg.info);
    }
    else if (t == "admin_matches" || t == "admin_reports")
    {
      M_Colors.osGot(t, msg.list);
    }
    else if (t == "admin_stats")
    {
      M_Colors.osGot(t, msg.stats);
    }
    else if (t == "admin_settings")
    {
      M_Colors.osGot(t, msg.settings);
    }
    else if (t == "queued")
    {
      if (C.statusText != null && !C.matched)
      {
        var c:Int = msg.count;
        C.statusText.text = c <= 1 ? "waiting for someone to join..." : c + " people searching...";
        if (msg.party == true) C.statusText.text = c + "/4 in the party queue\n(3 people = starts after 25 sec)";
      }
    }
    else if (t == "match")
    {
      M_Screens3.onMatched(msg);
    }
    else if (t == "relay")
    {
      onRelay(msg.data, msg.slot);
    }
    else if (t == "opponent_left")
    {
      if (C.matchActive && !C.inMatch && C.manualParts.length > 0)
      {
        // keep the install-by-hand screen up so they can still copy the link
        M_Stickers.leaveMatch();
        return;
      }
      if (C.matchActive && !C.inMatch)
      {
        M_Songs.waitStatus("OPPONENT LEFT\ngoing back...");
        later(2, function(t:Dynamic) {
          M_Stickers.leaveMatch();
          goScreen("menu");
        });
        return;
      }
      if (C.inMatch)
      {
        C.opponentLeft = true;
        M_Owner.refreshVs();
        if (C.goingToResults || C.screenName == "results") return; // already done, results handles it
        if (C.waitText != null)
        {
          C.waitText.text = "OPPONENT LEFT\nYOU WIN";
          C.waitText.visible = true;
        }
        M_Screens.uiSound("confirmMenu", 1.0);
        later(2, function(t:Dynamic) {
          M_Stickers.forfeitWin();
        });
      }
    }
    else if (t == "server_down")
    {
      onLost();
    }
    else if (t == "error")
    {
      if (msg.code == "banned")
      {
        M_Owner.gotKicked(msg.msg);
        return;
      }
      if (msg.code == "room" && (C.screenName == "lobby" || C.screenName == "lobbies"))
      {
        if (C.screenName == "lobby" && !C.matched) M_Lobbies.lbLeave("" + msg.msg);
        else if (C.lbStatus != null) C.lbStatus.text = "" + msg.msg;
        return;
      }
      if (msg.code == "room")
      {
        C.privateAction = null;
        if (C.statusText != null && C.screenName == "private") C.statusText.text = msg.msg;
        // couldnt join: show CREATE / JOIN again
        if (C.screenName == "private" && C.myRoomCode == null && !C.matched)
        {
          C.lobbyCode = null;
          M_Lobbies.showLobbyFrames([], null);
          for (p in C.privateParts) p.visible = true;
          for (r in C.ruleTexts) r.t.visible = true;
          M_Colors.refreshRules();
        }
        return;
      }
      if (msg.code == "auth")
      {
        // token no longer valid, make them log in again
        setToken("");
        disconnect();
        if (C.statusText != null) C.statusText.text = "u got logged out, go back and LOGIN again";
        return;
      }
      if (C.statusText != null) C.statusText.text = "error: " + msg.msg;
      if (C.screenName == "owner") M_Owner.ownerStatus(msg.msg == "not allowed" ? "this account isnt an owner" : msg.msg);
    }
  }

  public function onRelay(data:Dynamic, ?slot:Dynamic):Void
  @:privateAccess
  {
    if (data == null || !C.matchActive) return;
    if (C.party && slot != null && M_Profile.partyRelay(data, Std.int(slot))) return;
    var type = data.type;
    if (type == "char")
    {
      var cid:String = "" + data.id;
      if (M_Screens2.charInfo(cid) != null) (C.oppChar = cid);
      return;
    }
    if (type == "pick")
    {
      M_Songs.onOpponentPicked(data);
      return;
    }
    if (type == "pick_ok")
    {
      // they have the song (or just installed it), go
      if (C.pick != null && !C.inMatch) M_Screens3.startSong();
      return;
    }
    if (type == "need_mod")
    {
      // the other player said yes to installing: send them my mod folder
      M_Songs.sendMyMod();
      return;
    }
    if (type == "sending")
    {
      if (C.waitingForPicker)
      {
        C.modWait = 0;
        C.pickerAcked = true;
        if (data.zipping == true) M_Songs.waitStatus(C.match.opponent + " is zipping the mod for u...\n(big mods take a bit)");
        else M_Songs.waitStatus(C.match.opponent + " is sending u the mod...\n" + data.pct + "%");
      }
      return;
    }
    if (type == "mod_ready")
    {
      if (C.waitingForPicker)
      {
        C.waitingForPicker = false;
        var mod = C.pick.mod;
        M_Songs.downloadZip(mod, serverUrl("/modfile?job=up-" + data.job), data.size, function(why:Dynamic) {
          // their upload didnt come thru, try GameBanana
          M_Songs.startInstall(mod);
        });
      }
      return;
    }
    if (type == "mod_send_fail")
    {
      if (C.waitingForPicker)
      {
        C.waitingForPicker = false;
        M_Songs.startInstall(C.pick.mod);
      }
      return;
    }
    if (type == "pick_fail")
    {
      M_Songs.waitStatus(C.match.opponent + " couldnt install that mod\ngoing back...");
      later(2.5, function(t:Dynamic) {
        M_Stickers.leaveMatch();
        goScreen("menu");
      });
      return;
    }
    if (type == "pick_no")
    {
      M_Songs.waitStatus("they dont have that mod and said no\ngoing back...");
      later(2.5, function(t:Dynamic) {
        M_Stickers.leaveMatch();
        goScreen("menu");
      });
      return;
    }
    if (type == "which_mod")
    {
      // they dont have my song and my game didnt find the mod at pick time, look again
      var found:Dynamic = null;
      try
      {
        found = M_Songs.findModForSong(data.song != null ? "" + data.song : (C.pick != null ? C.pick.song : null));
      }
      catch (e:Dynamic) {}
      if (found != null && C.pick != null) C.pick.mod = found;
      relay({type: "mod_info", mod: found});
      return;
    }
    if (type == "mod_info")
    {
      if (C.whichModWait <= 0 || C.pick == null) return;
      C.whichModWait = -1;
      if (data.mod != null)
      {
        C.pick.mod = data.mod;
        M_Songs.askInstall(C.pick.mod);
      }
      else M_Songs.missingBaseSong();
      return;
    }
    if (type == "pick_missing")
    {
      // they dont have that base game song (older/newer game), pick again
      if (C.match == null || C.match.side != "bf") return;
      C.pick = null;
      if (data.reason == "install") (C.pickNote = C.match.opponent + " couldnt install " + data.name + ". pick another song!");
      else (C.pickNote = C.match.opponent + " doesn't have " + data.name + " (different game version). pick another song!");
      C.pickNoteTime = 6;
      M_Screens.uiSound("cancelMenu", 1.0);
      M_Songs.goPick();
      return;
    }
    if (type == "pick_timeout")
    {
      var who = C.match.opponent;
      M_Songs.stopPickTimer();
      M_Stickers.leaveMatch();
      C.noticeMsg = who + " didnt choose a song in time";
      M_Screens.uiSound("cancelMenu", 1.0);
      goScreen("menu");
      return;
    }
    if (type == "rematch")
    {
      C.rematchOpp = true;
      if (C.rematchMe) M_Stickers.startRematch();
      else if (C.screenName == "results" && C.resultsShown) C.statusText.text = C.resultsBody + "\n\n" + C.match.opponent + " wants a rematch!";
      return;
    }
    if (type == "emote")
    {
      try
      {
        M_Stickers.showEmote("" + data.id, false);
      }
      catch (e:Dynamic) {}
      return;
    }
    if (type == "sticker")
    {
      if (data.s != null)
      {
        try
        {
          M_Stickers.showSticker("" + data.s, false);
        }
        catch (e:Dynamic) {}
      }
      return;
    }
    if (type == "n")
    {
      // opponents real note hit / miss
      if (C.inMatch) C.remoteNotes.push(data);
      return;
    }
    if (type == "installing")
    {
      M_Songs.waitStatus(C.match.opponent + " is installing the mod...\n" + data.pct + "%");
      return;
    }
    if (!C.inMatch) return;
    if (type == "ready")
    {
      C.opponentReady = true;
      M_Owner.tryStart();
    }
    else if (type == "score")
    {
      C.opponentScore = Std.int(data.score);
      C.opponentMisses = Std.int(data.misses);
      if (data.acc != null) (C.opponentAcc = "" + data.acc);
      if (data.combo != null) (C.opponentCombo = Std.int(data.combo));
      M_Owner.refreshVs();
    }
    else if (type == "done")
    {
      C.opponentScore = Std.int(data.score);
      C.opponentMisses = Std.int(data.misses);
      C.opponentFinished = true;
      M_Owner.refreshVs();
    }
  }

  public function patchTitleLogo():Void
  @:privateAccess
  {
    var st:Dynamic = FlxG.state;
    if (st == null) return;
    if (!Std.isOfType(st, TitleState)) return;
    if (C.titleFailed) return;
    // find the logo on the screen: the sprite that has the "bump" animation
    var logo:Dynamic = null;
    try
    {
      var mem:Array<Dynamic> = st.members;
      for (m in mem)
      {
        if (logo == null && m != null && Std.isOfType(m, FlxSprite) && m.animation != null && m.animation.getByName("bump") != null) logo = m;
      }
    }
    catch (e:Dynamic)
    {
      C.titleFailed = true;
      return;
    }
    if (logo == null || logo == C.patchedLogo) return;
    C.patchedLogo = logo;
    C.titleFailed = true; // only try once per logo, if anything below breaks it wont repeat every frame
    var frames = Paths.getSparrowAtlas("online/titleLogo");
    if (frames != null)
    {
      logo.frames = frames;
      logo.animation.addByPrefix("bump", "logo bumpin", 24, false);
      logo.animation.play("bump", true);
    }
    C.titleFailed = false;
  }

  /**
   * The game remembers the highlighted button and selects it again BEFORE ONLINE gets re-added.
   * If it remembered ONLINE, that slot doesnt exist yet = crash. Checked every frame so it
   * covers every way of leaving the menu (settings, back, etc).
   */
  public function keepMenuSlotSafe():Void
  @:privateAccess
  {
    if (C.mainMenuSlots <= 0 || C.inMatch) return;
    try
    {
      if (MainMenuState.rememberedSelectedIndex >= C.mainMenuSlots) MainMenuState.rememberedSelectedIndex = C.mainMenuSlots - 1;
    }
    catch (e:Dynamic)
    {
      trace("FNFOnline: couldnt fix the menu selection: " + e);
      C.mainMenuSlots = 0; // dont retry every frame, that would cause lag
    }
  }

  public function addMenuButton(st:Dynamic):Void
  @:privateAccess
  {
    var items = st.menuItems;
    if (items == null) return;
    var normalCount = items.length;

    // the menu can get rebuilt (options, mods menu): dont add ONLINE twice
    for (i in 0...items.length)
    {
      try
      {
        if (items.members[i] != null && items.members[i].name == "online") return;
      }
      catch (e:Dynamic) {}
    }

    C.mainMenuSlots = normalCount;

    // PC uses mainmenu/online (.png), phones use mainmenu/onlinePhone (.astc)
    var phone:Bool = FlxG.onMobile;
    // PC only: "list" = ONLINE at the end of the centered list (like the original), "side" = pinned bottom-left
    var pcLayout:String = "list";
    st.createMenuItem("online", phone ? "mainmenu/onlinePhone" : "mainmenu/online", function() {
      st.startExitState(function() {
        return makeOnlineState("menu");
      });
      // the game remembers the ONLINE slot, but next time the menu gets built without ONLINE first
      // and that slot doesnt exist yet = crash. point it at a slot that always exists instead
      try
      {
        MainMenuState.rememberedSelectedIndex = normalCount - 1;
      }
      catch (e:Dynamic) {}
      C.backToOnline = true;
    });

    if (phone)
    {
      // phone: keep the standard menu choices centered, ONLINE shortcut above OPTIONS on the left
      var spacing = 160;
      var top = (FlxG.height - (spacing * (normalCount - 1))) / 2;
      for (i in 0...normalCount)
      {
        var m = items.members[i];
        m.ID = i;
        m.x = FlxG.width / 2;
        m.y = top + spacing * i;
        m.scrollFactor.set(0, 0.4);
      }
      var onlineItem = items.members[items.length - 1];
      onlineItem.ID = normalCount;
      onlineItem.x = FlxG.width * 0.08;
      onlineItem.y = FlxG.height * 0.56;
      onlineItem.scrollFactor.set(0, 0.4);
    }
    else if (pcLayout == "side")
    {
      // PC "side": the normal buttons keep the game's own layout, ONLINE is pinned to the bottom-left corner
      var spacing2 = 160;
      var top2 = (FlxG.height - (spacing2 * (normalCount - 1))) / 2;
      for (i in 0...normalCount)
      {
        var m2 = items.members[i];
        m2.ID = i;
        m2.x = FlxG.width / 2;
        m2.y = top2 + spacing2 * i;
        m2.scrollFactor.set(0, 0.4);
      }
      var onlinePc = items.members[items.length - 1];
      onlinePc.ID = normalCount;
      onlinePc.scale.set(0.8, 0.8);
      onlinePc.updateHitbox();
      onlinePc.x = 30 + onlinePc.width / 2;
      onlinePc.y = FlxG.height - 175;
      onlinePc.scrollFactor.set(0, 0);
    }
    else
    {
      // PC "list" (the original): ONLINE goes at the end of the centered list, press DOWN to scroll to it
      var spacing3 = 160;
      var top3 = (FlxG.height - (spacing3 * (items.length - 1))) / 2;
      for (i in 0...items.length)
      {
        var m3 = items.members[i];
        m3.ID = i;
        m3.x = FlxG.width / 2;
        m3.y = top3 + spacing3 * i;
        m3.scrollFactor.set(0, 0.4);
      }
    }

    // coming back from online: highlight ONLINE again
    if (C.backToOnline)
    {
      C.backToOnline = false;
      items.selectItem(items.length - 1);
    }
  }

  public function makeOnlineState(name:String):Dynamic
  @:privateAccess
  {
    C.screenName = name;
    var s = new MusicBeatState();
    C.onlineState = s;
    return s;
  }

  public function later(sec:Float, fn:Dynamic):Dynamic
  @:privateAccess
  {
    var tm = new FlxTimer();
    C.myTimers.push(tm);
    tm.start(sec, function(t:Dynamic) {
      C.myTimers.remove(tm);
      fn(t);
    });
    return tm;
  }

  /** freeplay leaves timers behind (song preview loop) that crash once its gone. kill them before leaving it */
  public function leaveFreeplayClean():Void
  @:privateAccess
  {
    try
    {
      var sub:Dynamic = FlxG.state.subState;
      if (sub == null || !Std.isOfType(sub, FreeplayState)) return;
      try
      {
        sub.clearPreviews();
      }
      catch (e:Dynamic) {}
      C.deadFreeplay = sub;
      C.deadFreeplayTime = 1800; // mod transfers can take a while, keep watching
      var list:Array<Dynamic> = FlxTimer.globalManager._timers; // Reflect is blocked in scripts
      if (list != null)
      {
        for (tm in list.copy())
          if (C.myTimers.indexOf(tm) < 0) tm.cancel();
      }
    }
    catch (e:Dynamic) {}
  }

  /** a preview that finishes loading after freeplay closed still adds a timer, keep cancelling those */
  public function updateDeadFreeplay(elapsed:Float):Void
  @:privateAccess
  {
    if (C.deadFreeplay == null) return;
    C.deadFreeplayTime = C.deadFreeplayTime - (elapsed);
    C.deadFreeplayTick = C.deadFreeplayTick + (elapsed);
    if (C.deadFreeplayTick < 1) return; // once a second is enough, its just leftover timers
    (C.deadFreeplayTick = 0);
    try
    {
      C.deadFreeplay.clearPreviews();
    }
    catch (e:Dynamic) {}
    if (C.deadFreeplayTime <= 0) (C.deadFreeplay = null);
  }

  public function goScreen(name:String):Void
  @:privateAccess
  {
    M_Screens.killHomeTweens();
    leaveFreeplayClean();
    C.busy = true;
    FlxG.switchState(function() {
      try
      {
        return makeOnlineState(name);
      }
      catch (e:Dynamic)
      {
        trace("FNFOnline: screen " + name + " broke: " + e);
        C.onlineState = null;
        C.screenName = "";
        C.busy = false;
        return new MainMenuState();
      }
    });
  }

  /** the online menu song (loops), only starts it if its not already playing */
  public function playOnlineMusic():Void
  @:privateAccess
  {
    try
    {
      // credits have their own song (music/onlineCredits), every other screen the online menu song
      FunkinSound.playMusic(C.screenName == "credits" ? "onlineCredits" : "onlineMenu", {
        overrideExisting: true,
        restartTrack: false,
        persist: true,
        loop: C.screenName != "credits", // the credits song plays once, then u leave
        mapTimeChanges: false
      });
    }
    catch (e:Dynamic)
    {
      trace("FNFOnline: online music failed: " + e);
    }
  }

  public function goMainMenu():Void
  @:privateAccess
  {
    try
    {
      FunkinSound.playMusic("freakyMenu", {overrideExisting: true, restartTrack: false, persist: true});
    }
    catch (e:Dynamic) {}
    M_Screens.killHomeTweens();
    leaveFreeplayClean();
    if (!C.matchActive) disconnect();
    C.busy = true;
    C.onlineState = null;
    C.screenName = "";
    FlxG.switchState(function() {
      return new MainMenuState();
    });
  }
}
