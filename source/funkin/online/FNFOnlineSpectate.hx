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

// LEADERBOARD, SPECTATING, RESULTS, RANKED
//
// buildRanks() = leaderboard
// buildSpec() = spectate screen. specLaunch() = opens the song for spectators
// specInstall() = downloads the mod for a spectator if they dont have it
// gotRound() = round results (best of 3)
// buildMode() = the RANKED screen (normal / best of 3 / party)
// myAcc() = ur accuracy
//
// sections in here: announce, invites, friends, ranks, spectate

class FNFOnlineSpectate
{
  public function new() {}

  // links to the main file (C = all the shared variables) and the other parts
  public var C:FNFOnline = null;
  public var M_Chat:FNFOnlineChat = null;
  public var M_Network:FNFOnlineNetwork = null;
  public var M_Profile:FNFOnlineProfile = null;
  public var M_Screens:FNFOnlineScreens = null;
  public var M_Screens2:FNFOnlineScreens2 = null;
  public var M_Screens3:FNFOnlineScreens3 = null;
  public var M_Songs:FNFOnlineSongs = null;
  public var M_Stickers:FNFOnlineStickers = null;

  /** the main file calls this when the mod loads */
  public function linkUp():Void
  @:privateAccess
  {
    C = FNFOnline.instance;
    M_Chat = C.M_Chat;
    M_Network = C.M_Network;
    M_Profile = C.M_Profile;
    M_Screens = C.M_Screens;
    M_Screens2 = C.M_Screens2;
    M_Screens3 = C.M_Screens3;
    M_Songs = C.M_Songs;
    M_Stickers = C.M_Stickers;
  }


  public function showAnnouncement(msg:String, id:String):Void
  @:privateAccess
  {
    if (msg == null || msg == "" || id == C.lastAnnId) return;
    var host:Dynamic = null;
    var cams:Array<Dynamic> = null;
    if (C.onlineState != null && FlxG.state == C.onlineState) host = C.onlineState;
    else if (C.inMatch && PlayState.instance != null && FlxG.state == PlayState.instance)
    {
      host = PlayState.instance;
      cams = [PlayState.instance.camHUD];
    }
    if (host == null)
    {
      C.pendingAnn = msg; // show it on the next online screen
      (C.lastAnnId = id);
      return;
    }
    C.lastAnnId = id;
    putBanner(host, cams, msg);
  }

  public function putBanner(host:Dynamic, cams:Dynamic, msg:String):Void
  @:privateAccess
  {
    try
    {
      var t = new FlxText(50, 0, FlxG.width - 100, "ANNOUNCEMENT\n" + msg, 26);
      t.setFormat(M_Screens.digitFont(), 26, 0xFFFFD84A, "center", FlxTextBorderStyle.OUTLINE, 0xFF000000);
      t.borderSize = 2;
      var bg = new FlxSprite(0, 0);
      bg.makeGraphic(FlxG.width, Std.int(t.height + 24), 0xDD000000);
      bg.y = FlxG.height * 0.16;
      t.y = bg.y + 12;
      if (cams != null)
      {
        bg.cameras = cams;
        t.cameras = cams;
      }
      host.add(bg);
      host.add(t);
      M_Screens.uiSound("confirmMenu", 0.6);
      M_Network.later(9, function(tm:Dynamic) {
        fadeAway(host, bg);
        fadeAway(host, t);
      });
    }
    catch (e:Dynamic) {}
  }

  public function fadeAway(host:Dynamic, spr:Dynamic):Void
  @:privateAccess
  {
    try
    {
      FlxTween.tween(spr, {alpha: 0}, 0.5, {
        onComplete: function(tw:Dynamic) {
          try
          {
            host.remove(spr, true);
            spr.destroy();
          }
          catch (e:Dynamic) {}
        }
      });
    }
    catch (e:Dynamic) {}
  }

  public function updateAnnouncement(elapsed:Float):Void
  @:privateAccess
  {
    if (C.pendingAnn != null && C.onlineState != null && FlxG.state == C.onlineState && !C.busy)
    {
      var m = C.pendingAnn;
      C.pendingAnn = null;
      putBanner(C.onlineState, null, m);
    }
  }

  public function showInvite(from:String, code:String, ?kind:String):Void
  @:privateAccess
  {
    if (C.onlineState == null || FlxG.state != C.onlineState || C.matched || C.inviteOpen || C.loginOpen) return;
    if (C.screenName != "menu" && C.screenName != "friends" && C.screenName != "ranks" && C.screenName != "search" && C.screenName != "profile") return;
    if (C.deviceOpen) return;
    try
    {
      if (C.newsOpen) return;
    }
    catch (e:Dynamic) {}
    C.inviteOpen = true;
    C.invCode = code;
    C.invKind = kind == "friend" ? "friend" : "room";
    C.invFrom = from;
    var dim = new FlxSprite();
    dim.makeGraphic(FlxG.width, FlxG.height, 0xAA000000);
    var box = M_Screens.makeBox(760, 300, 40);
    box.screenCenter();
    var body = M_Screens.makeText(box.y + 40, C.invKind == "friend" ? from + " sent u a friend request!" : from + " invited u to play!", 36);
    C.invJoin = M_Screens.bigText(0, box.y + box.height - 110, C.invKind == "friend" ? "ACCEPT" : "JOIN");
    C.invJoin.x = FlxG.width / 2 - C.invJoin.width - 60;
    C.invNo = M_Screens.bigText(0, box.y + box.height - 110, C.invKind == "friend" ? "DECLINE" : "NO");
    C.invNo.x = FlxG.width / 2 + 60;
    C.invParts = [dim, box, body, C.invJoin, C.invNo];
    for (p in C.invParts) C.onlineState.add(p);
    M_Screens.uiSound("confirmMenu", 1.0);
  }

  public function closeInvite():Void
  @:privateAccess
  {
    C.inviteOpen = false;
    for (p in C.invParts)
    {
      try
      {
        C.onlineState.remove(p, true);
        p.destroy();
      }
      catch (e:Dynamic) {}
    }
    C.invParts = [];
  }

  public function updateInvite():Void
  @:privateAccess
  {
    if (C.invKind == "friend")
    {
      if (M_Screens.clicked(C.invJoin) || M_Screens.keyAccept())
      {
        closeInvite();
        M_Network.send({t: "friend_accept", name: C.invFrom});
        M_Screens.uiSound("confirmMenu", 1.0);
      }
      else if (M_Screens.clicked(C.invNo))
      {
        closeInvite();
        M_Network.send({t: "friend_decline", name: C.invFrom});
        M_Screens.uiSound("cancelMenu", 1.0);
      }
      else if (M_Screens.backPressed())
      {
        closeInvite(); // later: its still in FRIENDS > REQUESTS
        M_Screens.uiSound("cancelMenu", 1.0);
      }
      return;
    }
    if (M_Screens.clicked(C.invJoin) || M_Screens.keyAccept())
    {
      closeInvite();
      if (C.screenName == "search" && C.connected) M_Network.send({t: "cancel"});
      C.joinCode = C.invCode;
      M_Screens.uiSound("confirmMenu", 1.0);
      M_Network.goScreen("private");
    }
    else if (M_Screens.clicked(C.invNo) || M_Screens.backPressed())
    {
      closeInvite();
      M_Screens.uiSound("cancelMenu", 1.0);
    }
  }

  /** a friends-screen button or its box got tapped */
  public function fclick(lbl:Dynamic):Bool
  @:privateAccess
  {
    if (M_Screens.clicked(lbl)) return true;
    for (p in C.friendBtnBoxes) if (p.lbl == lbl) return p.lbl.visible && M_Screens.clicked(p.box);
    return false;
  }

  public function syncFriendBoxes():Void
  @:privateAccess
  {
    for (p in C.friendBtnBoxes)
    {
      p.box.visible = p.lbl.visible;
      p.box.alpha = p.lbl.alpha;
    }
  }

  public function buildFriends():Void
  @:privateAccess
  {
    C.loginOpen = false;
    C.loginParts = [];
    C.friendRows = [];
    C.friendSel = 0;
    C.friendScroll = 0;
    C.friendTimer = 0;
    var title = M_Screens.bigText(0, 12, "FRIENDS");
    title.screenCenter(FlxAxes.X);
    C.onlineState.add(title);

    // tabs: friends | requests
    (C.tabFriends = new FlxText(0, 80, 0, "MY FRIENDS", 26));
    C.tabFriends.setFormat(M_Screens.digitFont(), 26, 0xFFFFFFFF, "left", FlxTextBorderStyle.OUTLINE, 0xFF000000);
    C.tabFriends.borderSize = 2;
    C.tabRequests = new FlxText(0, 80, 0, "REQUESTS (0)", 26);
    C.tabRequests.setFormat(M_Screens.digitFont(), 26, 0xFFFFFFFF, "left", FlxTextBorderStyle.OUTLINE, 0xFF000000);
    C.tabRequests.borderSize = 2;
    C.tabFriends.x = FlxG.width / 2 - C.tabFriends.width - 40;
    C.tabRequests.x = FlxG.width / 2 + 40;
    C.onlineState.add(C.tabFriends);
    C.onlineState.add(C.tabRequests);

    var dark = new FlxSprite(60, 115);
    dark.makeGraphic(FlxG.width - 120, C.FRIEND_ROWS * 40 + 15, 0x00000000);
    C.onlineState.add(dark);
    // each row = a little card: box, picture, online dot, name
    (C.friendCards = []);
    var PX:Float = M_Screens.layoutShift(); // rows were placed for a 1280 wide game
    for (i in 0...C.FRIEND_ROWS)
    {
      var y = 120 + i * 40;
      var box = M_Screens.styledBox(1080, 37, 0xFFFFFFFF, 3); // white so it can be tinted
      box.x = 100 + PX;
      box.y = y;
      C.onlineState.add(box);
      var pic = new FlxSprite(108 + PX, y + 3);
      pic.antialiasing = true;
      C.onlineState.add(pic);
      var dot = new FlxSprite(146 + PX, y + 12);
      dot.makeGraphic(14, 14, 0x00000000, true);
      FlxSpriteUtil.drawCircle(dot, 7, 7, 6, 0xFFFFFFFF, {thickness: 2, color: 0xFF000000});
      C.onlineState.add(dot);
      var t = new FlxText(170 + PX, y + 5, 990, "", 24);
      t.setFormat(M_Screens.digitFont(), 24, 0xFFFFFFFF, "left", FlxTextBorderStyle.OUTLINE, 0xFF000000);
      t.borderSize = 2;
      C.onlineState.add(t);
      C.friendRows.push(t);
      C.friendCards.push({box: box, pic: pic, dot: dot, pfp: ""});
    }

    // friends view: CHAT INVITE WATCH / ADD REMOVE
    var by = 115 + C.FRIEND_ROWS * 40 + 30;
    C.fChatBtn = M_Screens.bigText(0, by, "CHAT");
    C.fInviteBtn = M_Screens.bigText(0, by, "INVITE");
    C.fWatchBtn = M_Screens.bigText(0, by, "WATCH");
    C.fAddBtn = M_Screens.bigText(0, by + 84, "ADD");
    C.fRemoveBtn = M_Screens.bigText(0, by + 84, "REMOVE");
    C.fJoinBtn = M_Screens.bigText(0, by + 84, "JOIN");
    C.fJoinBtn.x = FlxG.width / 2 - C.fJoinBtn.width / 2;
    C.fJoinBtn.color = 0xFF7CFF7C;
    C.onlineState.add(C.fJoinBtn);
    // requests view: ACCEPT DECLINE
    (C.fAcceptBtn = M_Screens.bigText(0, by, "ACCEPT"));
    C.fDeclineBtn = M_Screens.bigText(0, by, "DECLINE");
    // 3 even columns (CHAT INVITE WATCH / ADD JOIN REMOVE), every box the same width
    var xs = [-1, 0, 1, -1, 1, -0.55, 0.55];
    var btns = [C.fChatBtn, C.fInviteBtn, C.fWatchBtn, C.fAddBtn, C.fRemoveBtn, C.fAcceptBtn, C.fDeclineBtn];
    var cols = [C.COL_BLUE, C.COL_PURPLE, C.COL_ORANGE, C.COL_GREEN, C.COL_RED, C.COL_GREEN, C.COL_RED];
    var uw:Float = C.fJoinBtn.width;
    for (b in btns) if (b.width > uw) uw = b.width;
    uw += 50;
    // never closer than a box (+ a gap), never wider than the monitor's screen
    var colGap:Float = Math.max(uw + 24, Math.min(340, (M_Screens.safeR() - M_Screens.safeL()) / 3));
    C.friendBtnBoxes = [];
    for (i in 0...btns.length)
    {
      var cx:Float = FlxG.width / 2 + xs[i] * colGap;
      btns[i].x = cx - btns[i].width / 2;
      var bx = M_Screens.styledBox(Std.int(uw), 80, cols[i], 6);
      bx.x = cx - uw / 2;
      bx.y = btns[i].y + (btns[i].height - 80) / 2;
      C.onlineState.add(bx);
      C.onlineState.add(btns[i]);
      C.friendBtnBoxes.push({lbl: btns[i], box: bx});
    }
    // JOIN (made earlier) gets a box too
    var jb = M_Screens.styledBox(Std.int(uw), 80, C.COL_BLUE, 6);
    jb.x = FlxG.width / 2 - uw / 2;
    jb.y = C.fJoinBtn.y + (C.fJoinBtn.height - 80) / 2;
    C.onlineState.insert(C.onlineState.members.indexOf(C.fJoinBtn), jb);
    C.fJoinBtn.color = 0xFFFFFFFF;
    C.friendBtnBoxes.push({lbl: C.fJoinBtn, box: jb});
    C.fAcceptBtn.color = 0xFF7CFF7C;
    C.fDeclineBtn.color = 0xFFFF7777;

    C.friendsStatusText = M_Screens.makeText(FlxG.height - 70, "loading friends...", 24);
    C.onlineState.add(C.friendsStatusText);
    M_Screens.addBackButton();
    setFriendView(C.friendView);
    if (C.pendingFriendAct != "") M_Network.later(0.1, function(t:Dynamic) {
      applyPendingFriendAct();
    });

    if (C.connected)
    {
      M_Network.send({t: "friends_list"});
      M_Network.send({t: "friend_requests"});
    }
    else M_Network.connect();
  }

  /** a word from the friends bar on the home screen: do that thing on the friends screen */
  public function applyPendingFriendAct():Void
  @:privateAccess
  {
    var a = C.pendingFriendAct;
    C.pendingFriendAct = "";
    if (a == "" || C.screenName != "friends" || C.onlineState == null) return;
    if (a == "requests")
    {
      if (C.friendView != "requests") setFriendView("requests");
      return;
    }
    if (C.friendView != "friends") setFriendView("friends");
    if (a == "add")
    {
      M_Screens2.openPopup("friend", false);
      return;
    }
    var btn = a == "chat" ? C.fChatBtn : (a == "invite" ? C.fInviteBtn : (a == "watch" ? C.fWatchBtn : (a == "join" ? C.fJoinBtn : C.fRemoveBtn)));
    if (btn != null)
    {
      btn.color = 0xFFFFE066; // the button to tap next is yellow
    }
    // (the "!" keeps the hint up when the friends list arrives)
    friendsStatus("pick a friend, then tap " + a.toUpperCase() + "!");
  }

  public function setFriendView(v:String):Void
  @:privateAccess
  {
    C.friendView = v;
    C.friendSel = 0;
    C.friendScroll = 0;
    var req = v == "requests";
    for (b in [C.fChatBtn, C.fInviteBtn, C.fWatchBtn, C.fAddBtn, C.fRemoveBtn, C.fJoinBtn]) b.visible = !req;
    C.fAcceptBtn.visible = req;
    C.fDeclineBtn.visible = req;
    syncFriendBoxes();
    C.tabFriends.alpha = req ? 0.5 : 1;
    C.tabRequests.alpha = req ? 1 : 0.5;
    renderFriends();
    if (req) friendsStatus(C.requestList.length == 0 ? "no friend requests rn" : C.requestList.length + " people want to be ur friend");
    else friendsStatus(C.friendList.length == 0 ? "no friends yet, press ADD" : "");
  }

  public function curList():Array<Dynamic>
  @:privateAccess
  {
    return C.friendView == "requests" ? C.requestList : C.friendList;
  }

  public function friendsStatus(msg:String):Void
  @:privateAccess
  {
    if (C.friendsStatusText != null && C.screenName == "friends") C.friendsStatusText.text = msg;
  }

  public function refreshTabs():Void
  @:privateAccess
  {
    if (C.tabRequests == null) return;
    C.tabRequests.text = "REQUESTS (" + C.requestCount + ")";
    C.tabRequests.color = C.requestCount > 0 ? 0xFFFFD84A : 0xFFFFFFFF;
  }

  public function friendsGotList(list:Array<Dynamic>, requests:Dynamic):Void
  @:privateAccess
  {
    if (requests != null) (C.requestCount = Std.int(requests));
    if (C.screenName != "friends" || C.onlineState == null) return;
    refreshTabs();
    var keep = (C.friendView == "friends" && C.friendSel < C.friendList.length) ? C.friendList[C.friendSel].name : null;
    C.friendList = list != null ? list : [];
    if (C.friendView != "friends") return;
    C.friendSel = 0;
    for (i in 0...C.friendList.length) if (C.friendList[i].name == keep) (C.friendSel = i);
    renderFriends();
    var on = 0;
    for (f in C.friendList) if (f.status != "offline") on++;
    if (C.friendsStatusText != null && C.friendsStatusText.text.indexOf("!") < 0 && C.friendsStatusText.text.indexOf("removed") < 0)
      friendsStatus(C.friendList.length == 0 ? "no friends yet, press ADD" : on + " of " + C.friendList.length + " online");
  }

  public function requestsGotList(list:Array<Dynamic>):Void
  @:privateAccess
  {
    C.requestList = list != null ? list : [];
    C.requestCount = C.requestList.length;
    if (C.screenName != "friends" || C.onlineState == null) return;
    refreshTabs();
    if (C.friendView == "requests")
    {
      if (C.friendSel >= C.requestList.length) (C.friendSel = C.requestList.length > 0 ? C.requestList.length - 1 : 0);
      renderFriends();
    }
  }

  public function friendColor(status:String):Int
  @:privateAccess
  {
    if (status == "offline") return 0xFF999999;
    if (status == "in a match") return 0xFFFFD84A;
    return 0xFF7CFF7C;
  }

  public function renderFriends():Void
  @:privateAccess
  {
    var list = curList();
    if (C.friendSel < C.friendScroll) (C.friendScroll = C.friendSel);
    if (C.friendSel >= C.friendScroll + C.FRIEND_ROWS) (C.friendScroll = C.friendSel - C.FRIEND_ROWS + 1);
    for (i in 0...C.friendRows.length)
    {
      var row = C.friendRows[i];
      var idx = C.friendScroll + i;
      var card = i < C.friendCards.length ? C.friendCards[i] : null;
      if (idx >= list.length)
      {
        row.visible = false;
        if (card != null)
        {
          card.box.visible = false;
          card.pic.visible = false;
          card.dot.visible = false;
        }
        continue;
      }
      var f = list[idx];
      row.visible = true;
      if (card != null)
      {
        card.box.visible = true;
        card.box.color = idx == C.friendSel ? 0xFF4A5AA8 : C.COL_NAVY;
        card.dot.visible = true;
        card.dot.color = friendColor("" + f.status);
        var pf = M_Screens.pfpOfProfile(f);
        if (card.pfp != pf)
        {
          card.pfp = pf;
          try
          {
            M_Profile.loadPfpInto(card.pic, pf);
            card.pic.setGraphicSize(31, 31);
            card.pic.updateHitbox();
          }
          catch (e:Dynamic) {}
        }
        card.pic.visible = true;
      }
      var unread:Int = f.unread != null ? Std.int(f.unread) : 0;
      if (C.friendView == "requests") row.text = f.name + (f.owner == true ? " [OWNER]" : "") + "   wants to be ur friend   (" + f.status + ")";
      else row.text = f.name + (f.owner == true ? " [OWNER]" : "") + M_Chat.badgeTag(f) + "   (" + f.status + ")" + (unread > 0 ? "   [" + unread + " new]" : "");
      row.color = idx == C.friendSel ? 0xFFFFFFFF : 0xFFCCCCCC;
      row.alpha = 1;
    }
    var sel = C.friendSel < list.length ? list[C.friendSel] : null;
    C.fRemoveBtn.alpha = sel != null ? 1.0 : 0.3;
    C.fInviteBtn.alpha = (sel != null && sel.status != "offline" && sel.status != "in a match") ? 1.0 : 0.3;
    C.fWatchBtn.alpha = (sel != null && sel.status == "in a match") ? 1.0 : 0.3;
    C.fChatBtn.alpha = sel != null ? 1.0 : 0.3;
    C.fAcceptBtn.alpha = sel != null ? 1.0 : 0.3;
    C.fDeclineBtn.alpha = sel != null ? 1.0 : 0.3;
    if (C.fJoinBtn != null) C.fJoinBtn.alpha = (sel != null && sel.status == "private room") ? 1.0 : 0.3;
    syncFriendBoxes();
  }

  public function updateFriends(elapsed:Float):Void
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
    C.friendTimer = C.friendTimer + (elapsed);
    if (C.friendTimer > 5 && C.connected)
    {
      C.friendTimer = 0;
      M_Network.send({t: "friends_list"});
      if (C.friendView == "requests") M_Network.send({t: "friend_requests"});
    }
    // tabs
    if (M_Screens.clicked(C.tabFriends) && C.friendView != "friends")
    {
      M_Screens.uiSound("scrollMenu", 1.0);
      setFriendView("friends");
      return;
    }
    if (M_Screens.clicked(C.tabRequests) && C.friendView != "requests")
    {
      M_Screens.uiSound("scrollMenu", 1.0);
      setFriendView("requests");
      if (C.connected) M_Network.send({t: "friend_requests"});
      return;
    }
    if (FlxG.keys.anyJustPressed([81])) // Q switches tabs
    {
      M_Screens.uiSound("scrollMenu", 1.0);
      setFriendView(C.friendView == "friends" ? "requests" : "friends");
      if (C.friendView == "requests" && C.connected) M_Network.send({t: "friend_requests"});
      return;
    }
    var list = curList();
    if (FlxG.keys.anyJustPressed([38, 87]) && C.friendSel > 0)
    {
      C.friendSel = C.friendSel - 1;
      renderFriends();
    }
    if (FlxG.keys.anyJustPressed([40, 83]) && C.friendSel < list.length - 1)
    {
      C.friendSel = C.friendSel + 1;
      renderFriends();
    }
    for (i in 0...C.friendRows.length)
    {
      if ((M_Screens.clicked(C.friendRows[i]) || (i < C.friendCards.length && C.friendCards[i].box.visible && M_Screens.clicked(C.friendCards[i].box))) && C.friendScroll + i < list.length)
      {
        C.friendSel = C.friendScroll + i;
        renderFriends();
      }
    }
    var sel = C.friendSel < list.length ? list[C.friendSel] : null;

    if (C.friendView == "requests")
    {
      if (sel != null && (fclick(C.fAcceptBtn) || M_Screens.keyAccept()))
      {
        M_Screens.uiSound("confirmMenu", 1.0);
        M_Network.send({t: "friend_accept", name: sel.name});
      }
      else if (sel != null && (fclick(C.fDeclineBtn) || FlxG.keys.anyJustPressed([46])))
      {
        M_Screens.uiSound("cancelMenu", 1.0);
        M_Network.send({t: "friend_decline", name: sel.name});
      }
      return;
    }

    if (sel != null && (fclick(C.fChatBtn) || M_Screens.keyAccept()))
    {
      M_Screens.uiSound("confirmMenu", 1.0);
      C.chatWith = "" + sel.name;
      C.chatGlobal = false;
      M_Network.goScreen("chat");
      return;
    }
    if (fclick(C.fAddBtn) || FlxG.keys.anyJustPressed([65])) // A
    {
      M_Screens2.openPopup("friend", false);
    }
    else if (sel != null && (fclick(C.fRemoveBtn) || FlxG.keys.anyJustPressed([46]))) // delete
    {
      M_Screens.uiSound("cancelMenu", 1.0);
      M_Network.send({t: "friend_remove", name: sel.name});
    }
    else if (sel != null && (fclick(C.fInviteBtn) || FlxG.keys.anyJustPressed([73]))) // I
    {
      if (sel.status == "offline" || sel.status == "in a match")
      {
        friendsStatus(sel.name + " cant be invited rn (" + sel.status + ")");
        return;
      }
      M_Screens.uiSound("confirmMenu", 1.0);
      C.inviteTarget = "" + sel.name;
      M_Network.goScreen("private");
    }
    else if (sel != null && (fclick(C.fJoinBtn) || FlxG.keys.anyJustPressed([74]))) // J
    {
      if (sel.status != "private room")
      {
        friendsStatus(sel.name + " isnt in a private room rn");
        return;
      }
      M_Screens.uiSound("confirmMenu", 1.0);
      C.joinFriendName = "" + sel.name;
      M_Network.goScreen("private");
    }
    else if (sel != null && (fclick(C.fWatchBtn) || FlxG.keys.anyJustPressed([86]))) // V
    {
      if (sel.status != "in a match")
      {
        friendsStatus(sel.name + " isnt in a match rn");
        return;
      }
      M_Screens.uiSound("confirmMenu", 1.0);
      C.specTarget = "" + sel.name;
      C.specReturn = "friends";
      M_Network.goScreen("spec");
    }
  }

  public function rankColor(rank:String):Int
  @:privateAccess
  {
    if (rank == "BRONZE") return 0xFFE0A060;
    if (rank == "SILVER") return 0xFFD8D8D8;
    if (rank == "GOLD") return 0xFFFFD84A;
    if (rank == "PLATINUM") return 0xFF7FE8D8;
    if (rank == "DIAMOND") return 0xFF7EC8FF;
    if (rank == "CHAMPION") return 0xFFFF7EE8;
    return 0xFFFFFFFF;
  }

  public function buildRanks():Void
  @:privateAccess
  {
    var title = M_Screens.bigText(0, 20, "RANKS");
    title.screenCenter(FlxAxes.X);
    C.onlineState.add(title);
    // the list sits in a rounded box, the PLAY button's blue with a black outline, scrollbar on the right
    (C.ranksPanelX = M_Screens.safeL() + 30);
    C.ranksPanelW = M_Screens.safeR() - M_Screens.safeL() - 60;
    C.ranksPanel = M_Screens.styledBox(Std.int(C.ranksPanelW), Std.int(C.RANKS_PANEL_H), C.RANKS_BLUE, 6);
    C.ranksPanel.x = C.ranksPanelX;
    C.ranksPanel.y = C.RANKS_PANEL_Y;
    C.onlineState.add(C.ranksPanel);
    C.ranksTrack = M_Screens.styledBox(14, Std.int(C.RANKS_PANEL_H - 36), 0xFF2E5FC0, 3);
    C.ranksTrack.x = C.ranksPanelX + C.ranksPanelW - 32;
    C.ranksTrack.y = C.RANKS_PANEL_Y + 18;
    C.onlineState.add(C.ranksTrack);
    C.ranksThumb = M_Screens.styledBox(14, 60, 0xFFFFFFFF, 3);
    C.ranksThumb.x = C.ranksTrack.x;
    C.ranksThumb.y = C.ranksTrack.y;
    C.onlineState.add(C.ranksThumb);
    C.ranksRows = [];
    C.ranksScroll = 0;
    C.ranksText = new FlxText(C.ranksPanelX + 24, C.RANKS_PANEL_Y + 20, C.ranksPanelW - 80, "loading...", 26);
    C.ranksText.setFormat(M_Screens.digitFont(), 26, 0xFFFFFFFF, "left", FlxTextBorderStyle.OUTLINE, 0xFF000000);
    C.ranksText.borderSize = 2;
    C.onlineState.add(C.ranksText);
    C.ranksMeText = M_Screens.makeText(C.RANKS_PANEL_Y + C.RANKS_PANEL_H + 12, "", 26);
    C.onlineState.add(C.ranksMeText);
    var info = M_Screens.makeText(C.RANKS_PANEL_Y + C.RANKS_PANEL_H + 50, "win online matches (best of 3) to rank up. private rooms dont count", 20);
    info.color = 0xFFAAAAAA;
    C.onlineState.add(info);
    M_Screens.addBackButton();
    C.ranksTimer = 0;
    fetchRanks();
  }

  public function fetchRanks():Void
  @:privateAccess
  {
    if (C.ranksBusy) return;
    C.ranksBusy = true;
    var me = C.myServerName != null ? C.myServerName : M_Network.getName();
    M_Songs.getJson(M_Network.serverUrl("/leaderboard?me=" + M_Songs.urlEncode(me != null ? me : "")), function(res:Dynamic) {
      C.ranksBusy = false;
      if (C.screenName != "ranks" || C.ranksText == null) return;
      var top:Array<Dynamic> = res.top;
      clearRankRows();
      if (top == null || top.length == 0)
      {
        C.ranksText.text = "nobody is ranked yet. win a match to be first!";
        C.ranksText.visible = true;
      }
      else
      {
        C.ranksText.visible = false;
        for (i in 0...top.length) addRankRow(i, top[i]);
        layoutRanks();
      }
      var mine = res.me;
      if (mine != null && C.ranksMeText != null)
      {
        C.ranksMeText.text = "YOU" + (mine.place != null ? " #" + mine.place : "") + ": " + mine.rank + " " + mine.rating + "  |  " + mine.w + "W " + mine.l + "L  |  streak " + mine.streak + " (best " + mine.best + ")";
        C.ranksMeText.color = rankColor("" + mine.rank);
      }
    }, function() {
      C.ranksBusy = false;
      if (C.screenName == "ranks" && C.ranksText != null) C.ranksText.text = "cant reach the server rn";
    });
  }

  public function clearRankRows():Void
  @:privateAccess
  {
    for (r in (C.ranksRows : Array<Dynamic>))
    {
      for (t in (r.parts : Array<Dynamic>))
      {
        try
        {
          C.onlineState.remove(t, true);
          t.destroy();
        }
        catch (e:Dynamic) {}
      }
    }
    C.ranksRows = [];
  }

  /** one row: place | name | rank + rating | wins / losses, in columns */
  public function addRankRow(i:Int, p:Dynamic):Void
  @:privateAccess
  {
    var left:Float = C.ranksPanelX + 24;
    var inner:Float = C.ranksPanelW - 80; // room for the scrollbar
    var cols:Array<Dynamic> = [
      {x: left, w: 70, s: "#" + (i + 1), c: i == 0 ? 0xFFFFE066 : 0xFFFFFFFF, a: "left"},
      {x: left + 70, w: inner * 0.42, s: "" + p.name + (p.owner == true ? " [OWNER]" : "") + M_Chat.badgeTag(p), c: 0xFFFFFFFF, a: "left"},
      {x: left + 70 + inner * 0.42, w: inner * 0.3, s: p.rank + " " + p.rating, c: rankColor("" + p.rank), a: "left"},
      {x: left + 70 + inner * 0.72, w: inner * 0.28 - 70, s: p.w + "W " + p.l + "L", c: 0xFFFFFFFF, a: "right"}
    ];
    var parts:Array<Dynamic> = [];
    for (c in cols)
    {
      var t = new FlxText(c.x, 0, c.w, c.s, 26);
      t.setFormat(M_Screens.digitFont(), 26, c.c, c.a, FlxTextBorderStyle.OUTLINE, 0xFF000000);
      t.borderSize = 2;
      C.onlineState.add(t);
      parts.push(t);
    }
    C.ranksRows.push({parts: parts});
  }

  public function ranksMaxScroll():Float
  @:privateAccess
  {
    return Math.max(0, C.ranksRows.length * C.RANKS_ROW_H - (C.RANKS_PANEL_H - 32));
  }

  /** places the rows for the current scroll, hides the ones outside the box, moves the scrollbar */
  public function layoutRanks():Void
  @:privateAccess
  {
    if (C.ranksPanel == null) return;
    var maxS = ranksMaxScroll();
    if (C.ranksScroll < 0) (C.ranksScroll = 0);
    if (C.ranksScroll > maxS) (C.ranksScroll = maxS);
    var top:Float = C.RANKS_PANEL_Y + 16;
    var bottom:Float = C.RANKS_PANEL_Y + C.RANKS_PANEL_H - 16;
    for (i in 0...C.ranksRows.length)
    {
      var y:Float = top + i * C.RANKS_ROW_H - C.ranksScroll;
      var inside:Bool = y >= top - 2 && y + C.RANKS_ROW_H <= bottom + 2;
      for (t in (C.ranksRows[i].parts : Array<Dynamic>))
      {
        t.y = y + (C.RANKS_ROW_H - t.height) / 2;
        t.visible = inside;
      }
    }
    // scrollbar: the thumb is as tall as the part you can see, and sits where you are in the list
    var trackH:Float = C.ranksTrack.height;
    var total:Float = Math.max(1, C.ranksRows.length * C.RANKS_ROW_H);
    var view:Float = C.RANKS_PANEL_H - 32;
    var thumbH:Int = Std.int(Math.max(30, Math.min(trackH, trackH * view / total)));
    if (Std.int(C.ranksThumb.height) != thumbH)
    {
      var ny = C.ranksThumb.y;
      C.onlineState.remove(C.ranksThumb, true);
      C.ranksThumb.destroy();
      C.ranksThumb = M_Screens.styledBox(14, thumbH, 0xFFFFFFFF, 3);
      C.ranksThumb.x = C.ranksTrack.x;
      C.ranksThumb.y = ny;
      C.onlineState.add(C.ranksThumb);
    }
    C.ranksThumb.y = C.ranksTrack.y + (maxS > 0 ? (trackH - thumbH) * C.ranksScroll / maxS : 0);
  }

  public function updateRanksScroll(elapsed:Float):Void
  @:privateAccess
  {
    if (C.ranksRows.length == 0) return;
    var before = C.ranksScroll;
    // finger / mouse drag on the box
    var pt = M_Screens.monitorOn() ? M_Screens.pointerWorld() : null;
    if (pt == null)
    {
      try
      {
        pt = {x: FlxG.mouse.screenX, y: FlxG.mouse.screenY};
      }
      catch (e:Dynamic) {}
    }
    if (TouchUtil.justPressed && pt != null && pt.x >= C.ranksPanelX && pt.x <= C.ranksPanelX + C.ranksPanelW && pt.y >= C.RANKS_PANEL_Y
      && pt.y <= C.RANKS_PANEL_Y + C.RANKS_PANEL_H) (C.ranksDragY = pt.y);
    if (C.ranksDragY >= 0)
    {
      if (TouchUtil.pressed && pt != null)
      {
        C.ranksScroll = C.ranksScroll - (pt.y - C.ranksDragY);
        C.ranksDragY = pt.y;
      }
      else (C.ranksDragY = -1);
    }
    // mouse wheel + keys
    try
    {
      if (FlxG.mouse.wheel != 0) (C.ranksScroll = C.ranksScroll - (FlxG.mouse.wheel * C.RANKS_ROW_H));
    }
    catch (e:Dynamic) {}
    if (FlxG.keys.anyPressed([38, 87])) (C.ranksScroll = C.ranksScroll - (400 * elapsed)); // up, w
    if (FlxG.keys.anyPressed([40, 83])) (C.ranksScroll = C.ranksScroll + (400 * elapsed)); // down, s
    if (C.ranksScroll != before) layoutRanks();
  }

  public function updateRanks(elapsed:Float):Void
  @:privateAccess
  {
    updateRanksScroll(elapsed);
    if (M_Screens.backPressed())
    {
      M_Screens.uiSound("cancelMenu", 1.0);
      M_Network.goScreen("menu");
      return;
    }
    C.ranksTimer = C.ranksTimer + (elapsed);
    if (C.ranksTimer > 15)
    {
      C.ranksTimer = 0;
      fetchRanks();
    }
  }

  public function buildSpec():Void
  @:privateAccess
  {
    if (!C.specResume)
    {
      C.specDataA = null;
      C.specDataB = null;
      C.specWinsA = 0;
      C.specWinsB = 0;
      C.specA = "";
      C.specB = "";
      C.specSong = "";
      C.specSeries = "";
      C.specPick = null;
      C.specJustWatched = false;
    }
    C.specResume = false;
    C.specWatching = false;
    C.specHud = null;
    var title = M_Screens.bigText(0, 20, "SPECTATING");
    title.screenCenter(FlxAxes.X);
    C.onlineState.add(title);
    C.specInfo = M_Screens.makeText(110, "joining " + (C.specTarget != null ? C.specTarget : "") + "s match...", 32);
    C.onlineState.add(C.specInfo);
    var dark = new FlxSprite(60, 230);
    dark.makeGraphic(FlxG.width - 120, 300, 0x00000000);
    C.onlineState.add(dark);
    C.specLeft = new FlxText(90, 250, FlxG.width / 2 - 120, "", 30);
    C.specLeft.setFormat(M_Screens.digitFont(), 30, 0xFF7CC8FF, "left");
    C.onlineState.add(C.specLeft);
    C.specRight = new FlxText(FlxG.width / 2 + 30, 250, FlxG.width / 2 - 120, "", 30);
    C.specRight.setFormat(M_Screens.digitFont(), 30, 0xFFFF8888, "right");
    C.onlineState.add(C.specRight);
    C.specStatus = M_Screens.makeText(FlxG.height * 0.78, C.specNote, 26);
    C.specNote = "";
    C.onlineState.add(C.specStatus);
    M_Screens.addBackButton();
    if (C.connected) M_Network.send({t: "spectate", name: C.specTarget});
    else M_Network.connect();
    refreshSpec();
  }

  /** opens the song they are playing (botplay, so u just watch). ms = how far into the song they are */
  public function specLaunch(ms:Float):Void
  @:privateAccess
  {
    if (C.specWatching || C.specPick == null || C.screenName != "spec") return;
    var song:Dynamic = null;
    try
    {
      song = M_Songs.findSong(C.specPick);
    }
    catch (e:Dynamic) {}
    if (song == null)
    {
      if (C.specPick.mod != null) specInstall(C.specPick.mod);
      else if (C.specStatus != null) C.specStatus.text = C.specSeries + "\nu dont have this song so u cant watch it,\nthe scores still show here";
      return;
    }
    // their picked characters in the chart (put back when the online menu comes back)
    try
    {
      M_Screens2.restoreChartChars();
      var dd:Dynamic = song.getDifficulty(C.specPick.diff, C.specPick.variation);
      if (dd != null) M_Screens2.setChartChars(dd, C.specCharA, C.specCharB);
    }
    catch (e:Dynamic) {}
    C.specWatching = true;
    C.specJustWatched = true;
    C.specLeft = null;
    C.specRight = null;
    C.specInfo = null;
    C.specStatus = null;
    C.specHud = null;
    M_Screens.killHomeTweens();
    C.busy = true;
    C.onlineState = null;
    C.screenName = "";
    C.launchParams = {
      targetSong: song,
      targetDifficulty: C.specPick.diff,
      targetVariation: C.specPick.variation,
      targetInstrumental: M_Screens3.instrumentalFor(song, C.specPick),
      practiceMode: true,
      botPlayMode: true,
      startTimestamp: ms > 4000 ? ms - 2000 : 0 // joined late: jump to about where they are
    };
    try
    {
      M_Screens3.useStageFolder(song, C.specPick);
    }
    catch (e:Dynamic) {}
    C.launchErr = "";
    if (!M_Screens3.launchSong(false)) specBack("couldnt load the song");
  }

  public function specSay(text:String):Void
  @:privateAccess
  {
    if (C.specStatus != null && C.screenName == "spec") C.specStatus.text = text;
  }

  public function specInstallFail(why:String):Void
  @:privateAccess
  {
    C.specInstalling = false;
    specSay(C.specSeries + "\ncouldnt get the mod (" + why + ")\nthe scores still show here");
  }

  public function specInstall(mod:Dynamic):Void
  @:privateAccess
  {
    if (C.specInstalling) return;
    C.specInstalling = true;
    var title = mod.title != null ? "" + mod.title : "the mod";
    specSay("they're playing a song from " + title + "\ngetting it for u...");
    if (mod.gbId != null)
    {
      specGbFiles(mod, mod.gbId);
      return;
    }
    var url = "https://gamebanana.com/apiv11/Util/Search/Results?_sModelName=Mod&_sOrder=best_match&_idGameRow=8694&_sSearchString=" + M_Songs.urlEncode(title);
    M_Songs.getJson(url, function(res:Dynamic) {
      var records:Array<Dynamic> = res._aRecords;
      var best:Dynamic = null;
      if (records != null) for (r in records) if (best == null && M_Songs.simpleName("" + r._sName) == M_Songs.simpleName(title)) best = r;
      if (best == null)
      {
        specInstallFail("couldnt find " + title + " on GameBanana");
        return;
      }
      specGbFiles(mod, best._idRow);
    }, function() {
      specInstallFail("couldnt reach GameBanana");
    });
  }

  public function specGbFiles(mod:Dynamic, gbId:Dynamic):Void
  @:privateAccess
  {
    M_Songs.getJson("https://gamebanana.com/apiv11/Mod/" + gbId + "?_csvProperties=_sName,_aFiles", function(res:Dynamic) {
      var files:Array<Dynamic> = res._aFiles;
      if (files == null || files.length == 0)
      {
        specInstallFail("it has no files on GameBanana");
        return;
      }
      // the server downloads + unpacks it (zip/rar/7z) and gives back a clean zip
      M_Network.postJson(M_Network.serverUrl("/modprep"), {url: files[0]._sDownloadUrl, name: M_Songs.installFolder(mod)}, function(r:Dynamic) {
        if (r.ok != true)
        {
          specInstallFail("" + r.error);
          return;
        }
        specPollPrep(mod, "" + r.job, 0);
      }, function() {
        specInstallFail("the server couldnt get it");
      }, 80000);
    }, function() {
      specInstallFail("couldnt reach GameBanana");
    });
  }

  public function specPollPrep(mod:Dynamic, job:String, tries:Int):Void
  @:privateAccess
  {
    M_Network.later(1.5, function(t:Dynamic) {
      if (!C.specInstalling) return;
      M_Songs.getJson(M_Network.serverUrl("/modstatus?job=" + job), function(st:Dynamic) {
        if (!C.specInstalling) return;
        if (st.state == "ready")
        {
          specDownload(mod, job, st.size);
          return;
        }
        if (st.state == "error")
        {
          specInstallFail("" + st.msg);
          return;
        }
        var what = st.state == "downloading" ? "server is downloading it... " + st.pct + "%" : "server is getting it ready...";
        specSay("getting " + mod.title + " for u\n" + what);
        if (tries < 400) specPollPrep(mod, job, tries + 1);
        else specInstallFail("took too long");
      }, function() {
        if (tries < 400) specPollPrep(mod, job, tries + 1);
        else specInstallFail("connection");
      });
    });
  }

  public function specDownload(mod:Dynamic, job:String, size:Dynamic):Void
  @:privateAccess
  {
    if (FlxG.onMobile && !M_Songs.canWriteMods())
    {
      if (M_Songs.isIOS())
      {
        // iPhone: the Shortcut unzips it into the mods folder
        (C.specInstalling = false);
        try
        {
          FlxG.openURL(M_Network.serverUrl("/sc?job=" + job));
        }
        catch (e:Dynamic) {}
        specSay("the Shortcut is installing " + mod.title + "\nwhen it says done, restart the game and spectate again");
        return;
      }
      specInstallFail("this phone cant install mods by itself");
      return;
    }
    var total:Float = (size != null && size > 0) ? size : 1;
    var loader = new URLLoader();
    loader.dataFormat = "binary";
    loader.addEventListener("progress", function(e:Dynamic) {
      if (!C.specInstalling) return;
      var tt:Float = e.bytesTotal > 0 ? e.bytesTotal : total;
      specSay("downloading " + mod.title + "...\n" + Std.int(e.bytesLoaded / tt * 100) + "%");
    });
    loader.addEventListener("complete", function(e:Dynamic) {
      if (!C.specInstalling) return;
      specUnpack(mod, loader.data);
    });
    loader.addEventListener("ioError", function(e:Dynamic) {
      specInstallFail("download failed");
    });
    try
    {
      loader.load(new URLRequest(M_Network.serverUrl("/modfile?job=" + job)));
    }
    catch (e:Dynamic)
    {
      specInstallFail("download failed");
    }
  }

  public function specUnpack(mod:Dynamic, bytes:Dynamic):Void
  @:privateAccess
  {
    specSay("installing " + mod.title + "...");
    try
    {
      var entries:Array<Dynamic> = FileUtil.readZIPFromBytes(bytes);
      var prefix:String = null;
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
        specInstallFail("thats not a V-Slice mod");
        return;
      }
      var root = "mods/" + M_Songs.installFolder(mod);
      M_Songs.modMkdir(root);
      for (en in entries)
      {
        var name:String = en.fileName;
        if (name.indexOf(prefix) != 0) continue;
        var rel = name.substr(prefix.length);
        if (rel == "" || rel.charAt(rel.length - 1) == "/") continue;
        if (!M_Songs.safeRelPath(rel)) continue;
        M_Songs.modWrite(root + "/" + rel, en.data);
      }
    }
    catch (e:Dynamic)
    {
      specInstallFail("couldnt save it: " + e);
      return;
    }
    specSay("installed! loading it...");
    C.specInstalling = false;
    // reloading mods restarts this script: remember that i was spectating
    M_Network.getName();
    C.save.data.specCarry = {sid: C.sid, target: C.specTarget, ret: C.specReturn};
    C.save.flush();
    C.netGen = C.netGen + 1;
    try
    {
      PolymodHandler.forceReloadAssets();
    }
    catch (e:Dynamic)
    {
      C.save.data.specCarry = null;
      C.save.flush();
      specInstallFail("couldnt load it, restart the game");
    }
  }

  /** back to the spectate screen (still watching the match) */
  public function specBack(note:String):Void
  @:privateAccess
  {
    C.specWatching = false;
    C.specHud = null;
    C.specResume = true;
    C.specNote = note;
    M_Network.goScreen("spec");
  }

  /** the score bar on top of the song */
  public function specSetupPlay():Void
  @:privateAccess
  {
    if (!C.specWatching || C.specHud != null) return;
    var play = PlayState.instance;
    if (play == null) return;
    C.stickerCam = null; // new song = new cameras
    (C.emoteShows = []);
    try
    {
      C.specHud = new FlxText(0, FlxG.onMobile ? FlxG.height * 0.13 : FlxG.height * 0.86, FlxG.width, "", 26);
      C.specHud.setFormat(M_Screens.digitFont(), 26, 0xFFFFFFFF, "center", FlxTextBorderStyle.OUTLINE, 0xFF000000);
      C.specHud.borderSize = 2;
      C.specHud.cameras = [play.camHUD];
      play.add(C.specHud);
      refreshSpecHud();
    }
    catch (e:Dynamic)
    {
      C.specHud = null;
    }
  }

  public function refreshSpecHud():Void
  @:privateAccess
  {
    if (C.specHud == null) return;
    try
    {
      var a = C.specDataA;
      var b = C.specDataB;
      var la = C.specA + "  " + (a != null ? a.score + " (" + (a.acc != null ? a.acc + "%" : "-") + ", " + a.misses + " miss)" : "-");
      var lb = C.specB + "  " + (b != null ? b.score + " (" + (b.acc != null ? b.acc + "%" : "-") + ", " + b.misses + " miss)" : "-");
      C.specHud.text = "WATCHING   " + lb + "   VS   " + la + "\npause = stop watching";
    }
    catch (e:Dynamic) {}
  }

  public function specLine(name:String):String
  @:privateAccess
  {
    var d:Dynamic = name == C.specA ? C.specDataA : (name == C.specB ? C.specDataB : null);
    if (d == null) return name + "\n\nwaiting...";
    var acc = d.acc != null ? d.acc + "%" : "-";
    return name + "\n\nscore " + d.score + "\nacc " + acc + "\ncombo " + (d.combo != null ? d.combo : 0) + "x\nmisses " + d.misses + (d.done == true ? "\n\nFINISHED" : "");
  }

  public function refreshSpec():Void
  @:privateAccess
  {
    if (C.specLeft == null || C.specRight == null || C.specInfo == null || C.screenName != "spec") return;
    C.specInfo.text = C.specA + "  vs  " + C.specB + (C.specSong != "" ? "\n" + C.specSong : "");
    C.specLeft.text = specLine(C.specA);
    C.specRight.text = specLine(C.specB);
  }

  public function onSpecMessage(msg:Dynamic):Void
  @:privateAccess
  {
    if (C.specWatching)
    {
      onSpecWhileWatching(msg);
      return;
    }
    if (C.screenName != "spec" || C.specStatus == null) return;
    var t = msg.t;
    if (t == "spec_start")
    {
      C.specA = "" + msg.a;
      C.specB = "" + msg.b;
      var w:Array<Dynamic> = msg.wins;
      if (w != null)
      {
        C.specWinsA = Std.int(w[0]);
        C.specWinsB = Std.int(w[1]);
      }
      C.specSeries = w != null ? "best of 3: " + C.specA + " " + w[0] + " - " + w[1] + " " + C.specB : "";
      C.specStatus.text = C.specSeries + "\nwaiting for the song...";
      M_Screens.uiSound("confirmMenu", 1.0);
      C.specReadyA = false;
      C.specReadyB = false;
      if (msg.pick != null) (C.specPick = msg.pick);
      if (msg.chars != null)
      {
        C.specCharA = msg.chars.a != null ? "" + msg.chars.a : null;
        C.specCharB = msg.chars.b != null ? "" + msg.chars.b : null;
      }
      // they are already playing: jump in
      if (msg.playing == true && C.specPick != null && !C.specJustWatched)
      {
        refreshSpec();
        specLaunch(msg.elapsed != null ? msg.elapsed : 0);
        return;
      }
    }
    else if (t == "spec")
    {
      var d = msg.data;
      var from = "" + msg.from;
      if (d.type == "char")
      {
        if (from == C.specA) (C.specCharA = "" + d.id);
        else if (from == C.specB) (C.specCharB = "" + d.id);
      }
      if (d.type == "pick")
      {
        C.specPick = d;
        C.specJustWatched = false;
        C.specReadyA = false;
        C.specReadyB = false;
        C.specSong = "song: " + (d.name != null ? d.name : d.song) + " (" + d.diff + ")";
        C.specDataA = null;
        C.specDataB = null;
        C.specStatus.text = C.specSeries + "\nloading the song...";
      }
      else if (d.type == "ready")
      {
        C.specStatus.text = C.specSeries + "\nplaying!";
        if (from == C.specA) (C.specReadyA = true);
        if (from == C.specB) (C.specReadyB = true);
        if (C.specReadyA && C.specReadyB && !C.specJustWatched)
        {
          refreshSpec();
          specLaunch(0);
          return;
        }
      }
      else if (d.type == "score" || d.type == "done")
      {
        var row:Dynamic = {score: d.score, misses: d.misses, acc: d.acc, combo: d.combo, done: d.type == "done"};
        if (from == C.specA) (C.specDataA = row);
        else if (from == C.specB) (C.specDataB = row);
      }
    }
    else if (t == "spec_round")
    {
      if (msg.winner != null && msg.winner == C.specA) (C.specWinsA = C.specWinsA + 1);
      else if (msg.winner != null && msg.winner == C.specB) (C.specWinsB = C.specWinsB + 1);
      C.specSeries = "best of 3: " + C.specA + " " + C.specWinsA + " - " + C.specWinsB + " " + C.specB;
      var who = msg.winner != null ? msg.winner + " won round " + msg.round : "round " + msg.round + " was a tie";
      C.specStatus.text = C.specSeries + "\n" + who + (msg.over == true ? "\nMATCH OVER" : "");
    }
    else if (t == "spec_end")
    {
      C.specStatus.text = msg.msg + "\npress back to leave";
    }
    refreshSpec();
  }

  /** messages that come while the song is open */
  public function onSpecWhileWatching(msg:Dynamic):Void
  @:privateAccess
  {
    var t = msg.t;
    if (t == "spec")
    {
      var d = msg.data;
      var from = "" + msg.from;
      if (d.type == "score" || d.type == "done")
      {
        var row:Dynamic = {score: d.score, misses: d.misses, acc: d.acc, combo: d.combo, done: d.type == "done"};
        if (from == C.specA) (C.specDataA = row);
        else if (from == C.specB) (C.specDataB = row);
      }
      else if (d.type == "emote")
      {
        // specA plays the bf side (right), specB the dad side (left)
        try
        {
          M_Stickers.showEmoteSide("" + d.id, from == C.specA, from);
        }
        catch (e:Dynamic) {}
      }
      else if (d.type == "pick")
      {
        C.specPick = d;
        C.specJustWatched = false;
        C.specSong = "song: " + (d.name != null ? d.name : d.song) + " (" + d.diff + ")";
      }
      refreshSpecHud();
    }
    else if (t == "spec_round")
    {
      if (msg.winner != null && msg.winner == C.specA) (C.specWinsA = C.specWinsA + 1);
      else if (msg.winner != null && msg.winner == C.specB) (C.specWinsB = C.specWinsB + 1);
      C.specSeries = "best of 3: " + C.specA + " " + C.specWinsA + " - " + C.specWinsB + " " + C.specB;
      var who = msg.winner != null ? msg.winner + " won round " + msg.round : "round " + msg.round + " was a tie";
      specBack(C.specSeries + "\n" + who + (msg.over == true ? "\nMATCH OVER" : ""));
    }
    else if (t == "spec_end") specBack(msg.msg + "\npress back to leave");
  }

  public function updateSpec(elapsed:Float):Void
  @:privateAccess
  {
    if (M_Screens.backPressed())
    {
      M_Screens.uiSound("cancelMenu", 1.0);
      if (C.connected) M_Network.send({t: "spectate_stop"});
      var back = C.specReturn;
      C.specReturn = "friends";
      M_Network.goScreen(back);
    }
  }
}
