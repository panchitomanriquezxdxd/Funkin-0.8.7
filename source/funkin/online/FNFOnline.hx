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
import funkin.modding.module.Module;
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
import funkin.modding.events.ScriptEvent;

// MAIN FILE
// all the shared variables live here, and this one gets the game events
// (song starts, notes hit, pause, song ends...) and passes them to the other files.
//
// every other file is its own script. they use C.scriptGet("x") / C.scriptSet("x", value) for the
// variables in here, and M_Name.scriptCall("fn", [args]) for functions in another file
// (Name = the part after FNFOnline).
//
// files: FNFOnlineNetwork, FNFOnlineScreens, FNFOnlineScreens2, FNFOnlineScreens3, FNFOnlineSongs, FNFOnlineLobbies, FNFOnlineSpectate, FNFOnlineChat, FNFOnlineProfile, FNFOnlineColors, FNFOnlineOwner, FNFOnlineStickers


// MAP OF THIS FILE (search for the section name to jump there)
// network ............ server link (HOST), connect, onMessage = everything the server sends
// title screen logo .. our logo on the title screen
// main menu button ... the ONLINE button on the main menu
// ui helpers ......... makeText, styledBox, clicked(), homeImg, fonts
// screens ............ home screen, credits, shop, PICK UR CHARACTER, login popups
// song picking ....... matches, picking songs, sending + installing mods
// lobbies ............ lobby list (PLAY) + inside a lobby
// private rooms ...... old code rooms
// friends / ranks .... friends list, leaderboard
// spectating ......... watching other players
// play mode screen ... RANKED screen
// chat with friends .. global chat + friend chat
// 3-4 player party ... party mode
// profile ............ profile screen + profile pictures
// owner tools ........ admin panel
// gameplay ........... stuff during the song
// stickers ........... stickers + emotes in a match
// shop prices are in SHOP_CHARS / SHOP_LOADS / SHOP_EMOTES (they also have to match server.js)

/**
 * FNF ONLINE
 * Adds ONLINE to the main menu, matchmaking, and 1v1 score battles.
 * Everything lives in this one module so it works as a normal mods folder mod.
 *
 * WHERE THINGS ARE (search for the "-----" headings):
 *   settings + state ........ server address, network / match variables (top of the class)
 *   save, network ........... login token, polling the server, messages from the server
 *   state hooks ............. runs when the game changes screen / every frame
 *   main menu button ........ adds ONLINE to the games main menu
 *   ui helpers .............. text, boxes, tap checks (clicked / tapOver), discord button, background + monitor
 *   screens ................. buildScreen / updateScreen: picks which online screen is shown
 *   home screen ............. layout, intro tweens, friends bar, press-and-release buttons, login popup
 *   search / song launch .... matchmaking screen, opening PlayState
 *   song picking, mods ...... freeplay picking, installing the opponents mod
 *   rooms, friends, chat .... private rooms, friends list, global/friend chat, stickers
 *   ranks, spectate, results  leaderboards, watching a match, best of 3
 *   profile, botplay, rules . profile screen, botplay check, room rules
 *   gameplay ................ everything that runs inside a match
 *
 * NOTE for the home screen art: files in images/online/home were drawn at two sizes.
 * play, rooms, globalchat, leaderboards, screen, login, logout, playPressed are game size.
 * friends, boxIn, boxOut and the wires were drawn at the concept picture size (2392x1080)
 * and are shrunk to 2/3 in code (homeImgPx).
 */
class FNFOnline extends Module
{
  // ===================================================================
  // The online server everyone connects to (hosted on Render).
  // For testing at home use something like "http://127.0.0.1:7777" instead.
  // examples: "https://my-fnf-server.onrender.com" or "http://192.168.1.5:7777"
  public var HOST:String = "https://funkinonlineservers.onrender.com";
  // ===================================================================

  public var PROTOCOL:Int = 24;
  public var SERVER_DOWN:String = "Server Is Down. Be Back Soon!";
  public var CONNECT_TIMEOUT:Float = 75; // free hosts can take ~1 min to wake up
  public var connectTimer:Float = 0;
  public var wakeShown:Bool = false;
  public var serverDown:Bool = false;

  // network
  // the game talks to the server with web requests (works on any normal web host)
  public var sid:Dynamic = null; // session id the server gave us
  public var connected:Bool = false;
  public var connecting:Bool = false;
  public var outbox:Array<Dynamic> = [];
  public var polling:Bool = false;
  public var pollTimer:Float = 0;
  public var pollSoon:Bool = false;
  public var netGen:Int = 0; // bumps every connect so old requests get ignored
  public var failCount:Int = 0;
  public var retryAt:Float = -1;
  public var lastPollMs:Int = 0; // when the last request went out
  public var MATCH_MIN_GAP_MS:Int = 100; // in a match, queued messages are batched: one request per this long at most
  public var lastScoreSent:String = ""; // last score update sent, to skip identical ones
  public var scoreAge:Float = 0; // seconds since that update

  // save
  public var save:Dynamic = null;

  // our own screen (a blank MusicBeatState we fill in)
  public var onlineState:Dynamic = null;
  public var screenName:String = "";

  // menu screen
  public var menuSel:Int = 0;
  public var playBox:Dynamic = null;
  public var loginBtn:Dynamic = null;
  public var backBtn:Dynamic = null;
  public var userText:Dynamic = null;
  public var busy:Bool = false;

  // login popup
  public var loginOpen:Bool = false;
  public var loginPlayAfter:Bool = false;
  public var loginParts:Array<Dynamic> = [];
  public var loginNameText:Dynamic = null;
  public var loginOk:Dynamic = null;
  public var loginPanel:Dynamic = null;
  public var nameInput:String = "";
  public var cursorTime:Float = 0;

  // search screen
  public var rings:Array<Dynamic> = [];
  public var ringTime:Float = 0;
  public var banner:Dynamic = null;
  public var statusText:Dynamic = null;
  public var matched:Bool = false;

  // match
  public var match:Dynamic = null;
  public var inMatch:Bool = false;
  public var swapped:Bool = false;
  public var setupDone:Bool = false;
  public var localReady:Bool = false;
  public var wantReady:Bool = false; // song is loaded, waiting for any cutscene to finish before saying ready
  public var readyWait:Float = 0;
  public var countdownCalls:Int = 0;
  public var opponentReady:Bool = false;
  public var allowedToStart:Bool = false;
  public var startPending:Bool = false;
  public var goingToResults:Bool = false;
  public var sendTimer:Float = 0;
  public var opponentScore:Int = 0;
  public var opponentMisses:Int = 0;
  public var opponentFinished:Bool = false;
  public var opponentLeft:Bool = false;
  public var finalScore:Int = 0;
  public var finalMisses:Int = 0;
  public var vsText:Dynamic = null;
  public var waitText:Dynamic = null;

  // results
  public var resultsShown:Bool = false;
  public var resultsWait:Float = 0;

  public var RECONNECT_TRIES:Int = 12;
  public var reconnecting:Bool = false;

  // ------------------------------------------------------------------ title screen logo
  // phones load the base games logo picture from their own compressed copy, so replacing images/logoBumpin.png
  // only swapped the xml there (= cut up logo). our logo has its own name and gets put on the title logo instead.

  public var patchedLogo:Dynamic = null;
  public var titleClass:Dynamic = null;
  public var titleClassTried:Bool = false;
  public var titleFailed:Bool = false;

  // ------------------------------------------------------------------ main menu button

  public var backToOnline:Bool = false;
  public var mainMenuSlots:Int = 0; // how many buttons the menu has before ONLINE is added

  // ---------- timers: ours are remembered so cleaning up freeplay's leftovers doesnt kill them

  public var myTimers:Array<Dynamic> = [];

  public var deadFreeplay:Dynamic = null;
  public var deadFreeplayTime:Float = 0;
  public var deadFreeplayTick:Float = 0;

  // button colors (from the home screen art)
  public var COL_BLUE:Int = 0xFF4886FF;
  public var COL_GREEN:Int = 0xFF5BC83C;
  public var COL_ORANGE:Int = 0xFFFFA400;
  public var COL_RED:Int = 0xFFE8382F;
  public var COL_PURPLE:Int = 0xFF7B54D9;
  public var COL_GRAY:Int = 0xFF4A4E66;
  public var COL_NAVY:Int = 0xFF262B45;

  public var backTapped:Bool = false;

  // ---------- discord button
  public var DISCORD_URL:String = "https://discord.gg/vNxKJyk6w";
  public var discordBtn:Dynamic = null;

  public var uiCam:Dynamic = null; // the small camera inside the monitor (null on the home screen + in songs)
  public var uiZoom:Float = 1;
  public var uiOX:Float = 0;
  public var uiOY:Float = 0;

  // ---------- home screen (the ONLINE menu: PLAY, friends, chat, rooms, leaderboards, profile)

  public var menuButtons:Array<Dynamic> = []; // {parts:[sprites], hit:sprite, id:String}
  public var noticeMsg:String = "";
  public var noticeText:Dynamic = null;

  public var playPressed:Dynamic = null;

  // ---------- layout notes
  // the home art is laid out for a 1280 wide screen. on wide phones the game is wider than that
  // (FlxG.width can be ~1600), so everything gets pushed right by HX to stay in the middle,
  // exactly like the concept picture. things that hug the screen edges (wires, picture panel,
  // discord, login/logout) use the real screen edges instead.
  public var HX:Float = 0;

  // ---------- fonts
  // DS-Digital = the digital clock font (most labels), LCD = status / notice lines, YoureGone = titles + big buttons.
  // The game moved its fonts between versions (0.8.7: assets/fonts, 0.8.9 preview: assets/ui/fonts) and 0.8.7 has
  // no LCD font, so every font is looked up once and falls back to DS-Digital if it isn't there.
  public var bigFontPath:String = null;
  public var lcdFontPath:String = null;

  // ---------- home screen animations
  // every sprite we tween is remembered so ALL its tweens can be cancelled before the screen goes away
  // (a tween running on a destroyed sprite = crash)

  public var homeAnimSprites:Array<Dynamic> = [];
  public var homeBase:Array<Float> = []; // the scale each remembered sprite has when nothing is happening to it
  public var homeAlive:Bool = false;
  public var homeScreen:Dynamic = null;
  public var homeFrameParts:Array<Dynamic> = [];
  public var kbNav:Bool = false; // arrow keys were used: show which button is selected
  public var pressTarget:String = ""; // what the finger / mouse went down on
  public var pressShown:Bool = false;
  public var pressCancelled:Bool = false; // the finger slid off the button: it stays cancelled until it is lifted

  public var boxInSpr:Dynamic = null;
  public var boxOutSpr:Dynamic = null;
  public var drawerHit:Dynamic = null;
  public var drawerLabels:Array<Dynamic> = [];
  public var drawerOpen:Bool = false;
  public var drawerBusy:Bool = false;
  public var friendsCircle:Dynamic = null;
  // the bar has the friends functions of the old friends menu, in 2 rows
  public var DRAWER_WORDS:Array<String> = ["ADD", "CHAT", "INVITE", "WATCH", "JOIN", "REMOVE", "REQUESTS"];
  public var DRAWER_IDS:Array<String> = ["add", "chat", "invite", "watch", "join", "remove", "requests"];
  public var drawerOffX:Array<Float> = [];
  public var drawerCellW:Array<Float> = [];
  public var pendingFriendAct:String = "";

  // ---------- credits: the finished pages (images/online/credits/page1..7), full screen, tap for the next one

  public var creditsBtn:Dynamic = null;
  public var creditsLabel:Dynamic = null;
  public var CREDIT_PAGES:Int = 11;
  public var creditPage:Int = 0;
  public var creditSpr:Dynamic = null;
  public var creditHint:Dynamic = null;
  public var CREDITS_LEN:Float = 116.0; // how long the credits song is (seconds), the pages split it evenly
  public var creditTime:Float = 0;

  // ---------- shop + funk tokens

  public var shopBtn:Dynamic = null;
  public var shopLabel:Dynamic = null;
  public var tokenIcon:Dynamic = null;
  public var tokenText:Dynamic = null;
  public var myTokens:Int = 0;

  // ---------- characters: the shop + picking one before a match
  // price is checked by the server too, this list is only for showing them
  public var SHOP_CHARS:Array<Dynamic> = [
    {id: "bf", name: "BOYFRIEND", price: 0},
    {id: "pico", name: "PICO", price: 100},
    {id: "dad", name: "DADDY DEAREST", price: 150},
    {id: "spooky", name: "SKID AND PUMP", price: 150},
    {id: "tankman", name: "TANKMAN", price: 200},
    {id: "mom", name: "MOMMY MEAREST", price: 250},
    {id: "monster", name: "MONSTER", price: 300},
    {id: "senpai", name: "SENPAI", price: 300},
    {id: "darnell", name: "DARNELL", price: 350},
    {id: "gf", name: "GIRLFRIEND", price: 500}
  ];
  public var myOwned:Array<String> = ["bf"];
  // loading screens (shown while the other player picks a song)
  public var SHOP_LOADS:Array<Dynamic> = [
    {id: "default", name: "CLASSIC", price: 0},
    {id: "buddies", name: "BUDDIES", price: 100},
    {id: "crew", name: "THE CREW", price: 150},
    {id: "vonline", name: "V-ONLINE", price: 200},
    {id: "evil", name: "EVIL JADS", price: 250},
    {id: "nunya", name: "NUNYA", price: 200},
    {id: "bfcracks", name: "BF CRACKS GF", price: 150}
  ];
  public var myLoadOwned:Array<String> = ["default"];
  // emotes (bought in the shop, used in a match with the emote button). nobody has any for free
  public var SHOP_EMOTES:Array<Dynamic> = [
    {id: "bfdance", name: "BF DANCE", price: 150}
  ];
  public var myEmoteOwned:Array<String> = [];
  public var shopTabEmotes:Dynamic = null;
  public var myLoadEq:String = "default";
  public var shopKind:String = "char";
  public var shopTabChars:Dynamic = null;
  public var shopTabLoads:Dynamic = null;
  public var myEq:String = "bf";
  public var pickNormal:Bool = true; // NORMAL = play as the songs own character (not a shop item, only in the pick menu)
  public var eqLoaded:Bool = false;
  public var oppChar:String = null;
  public var shopRows:Array<Dynamic> = [];
  public var shopStatus:Dynamic = null;
  public var shopTokenText:Dynamic = null;
  public var shopConfirm:String = "";
  public var shopConfirmTime:Float = 0;
  public var previewChars:Array<Dynamic> = [];
  public var charNext:String = "search";
  public var charCards:Array<Dynamic> = [];
  public var charList:Array<Dynamic> = [];
  public var charSel:Int = 0;
  public var loadingImg:Dynamic = null;

  public var previewErr:String = "";
  public var previewInfo:Array<Dynamic> = []; // {s, w, h, atlas} the size each preview shows at

  // ---------- scrolling lists (finger drag, mouse wheel, arrow keys)

  public var dragging:Bool = false;
  public var dragLastY:Float = 0;
  public var dragMoved:Float = 0;

  // ---------- the shop

  public var SHOP_ROW_H:Float = 150;
  public var SHOP_TOP:Float = 96;
  public var shopScroll:Float = 0;
  public var shopMaxScroll:Float = 0;

  // ---------- pick ur character (every time before a match)

  public var PICK_COLS:Int = 4;
  public var PICK_W:Float = 250;
  public var PICK_H:Float = 230;
  public var PICK_TOP:Float = 104;
  public var pickScroll:Float = 0;
  public var pickMaxScroll:Float = 0;

  // ---------- picked characters in the match

  public var charRestore:Dynamic = null; // {d, player, opponent} the songs real characters, put back after the match

  // ---------- players online counter on the menu

  public var onlineCountText:Dynamic = null;
  public var countTimer:Float = 0;
  public var countBusy:Bool = false;
  public var COUNT_EVERY:Float = 10;

  // ---------- popup (messages from the owner, warnings)

  public var oldPassTyped:String = "";
  public var pendingPass:Dynamic = null;

  public var newsParts:Array<Dynamic> = [];
  public var newsOk:Dynamic = null;
  public var newsOpen:Bool = false;

  public var newsShowingId:String = "";

  // ---------- login popup

  // name rules: 3 to 16 characters, letters numbers or symbols, no spaces
  public var NAME_MINLEN:Int = 3;
  public var NAME_MAXLEN:Int = 16;
  public var loginHint:Dynamic = null;
  public var loginOkBox:Dynamic = null;
  public var hintFlash:Float = 0;
  public var textFn:Dynamic = null;
  public var keyFn:Dynamic = null;
  public var useTextEvents:Bool = false;
  public var textSeen:Bool = false; // window text events really fired at least once
  public var kbFn:Dynamic = null;
  public var kbFnOk:Bool = false;
  public var keyChars:String = "";
  public var lastBackupTyped:String = null;
  public var wantSubmit:Bool = false;
  public var keyFnOk:Bool = false;
  public var LETTERS:String = "abcdefghijklmnopqrstuvwxyz";
  public var DIGITS:String = "0123456789";

  public var popupMode:String = "name";
  public var chatNormalFont:String = null;
  public var loginTitle:Dynamic = null;
  public var pendingName:String = "";
  public var authBusy:Bool = false;
  public var authGen:Int = 0;
  public var authTime:Float = 0;
  public var PASS_MINLEN:Int = 6;
  public var PASS_MAXLEN:Int = 64;

  /** popups where u can type spaces (sentences) */
  public var SPACE_MODES:Array<String> = ["chat", "report", "ban", "news", "blockmod", "timeout"];
  /** popups that start empty instead of with ur name */
  public var EMPTY_MODES:Array<String> = ["myname", "code", "friend", "announce", "dm", "oldpass", "newpass", "report", "ban", "mute", "badge", "rating", "rename", "news", "blockmod", "timeout", "blockword"];
  public var reportTarget:String = null;

  public var searchTime:Float = 0;
  public var discordHint:Dynamic = null;
  public var DISCORD_HINT_AFTER:Float = 180; // 3 minutes

  // ---------- starting the song (Transition.openPlayState, with backups for older / odd game versions)

  public var launchParams:Dynamic = null;
  public var launchTime:Float = -1; // -1 = not waiting for PlayState
  public var launchErr:String = "";
  public var LAUNCH_WAIT:Float = 45;
  public var launchFrom:Dynamic = null; // the state we were on when the song was started

  // ------------------------------------------------------------------ song picking (real freeplay)

  public var matchActive:Bool = false;
  public var pick:Dynamic = null; // {song, diff, variation, mod}
  public var picking:Bool = false;
  public var waitText0:String = "";
  public var waitLabel:Dynamic = null;
  public var resumeAfterInstall:Bool = false;

  public var freeplayPending:Bool = false;
  public var freeplayDelay:Float = 0;

  // song pick time limit
  public var PICK_TIME:Float = 90; // 1m 30s
  public var pickTimeLeft:Float = -1; // -1 = no timer running
  public var pickTimerText:Dynamic = null;
  public var pickTimerCam:Dynamic = null;

  public var pickHost:Dynamic = null; // the freeplay menu the timer text sits in
  public var pickNote:String = ""; // extra line under the timer (like "they dont have that song")
  public var pickNoteTime:Float = 0;
  public var pickStateAge:Float = 0;

  public var whichModWait:Float = -1;

  // ---------- wait screen (+ the install question)

  public var askParts:Array<Dynamic> = [];
  public var yesBtn:Dynamic = null;
  public var noBtn:Dynamic = null;
  public var asking:Bool = false;

  // ---------- mod straight from the other player (their mods folder -> zip -> server -> my mods folder)

  public var waitingForPicker:Bool = false;
  public var modWait:Float = 0;
  public var pickerAcked:Bool = false; // the picker answered need_mod (newer versions do right away)
  public var SEND_CHUNK:Int = 1500000; // ~1.5 MB per upload piece

  // sending works file by file now: small files go up together, big ones in pieces, the server zips it at the end.
  // (zipping the whole mod in the game used a ton of memory and froze / crashed it)
  public var upFiles:Array<Dynamic> = [];
  public var upKey:String = "";
  public var upFile:Int = 0; // which file
  public var upPart:Int = 0; // which piece of a big file
  public var upBytes:Dynamic = null; // the big file being sent
  public var upTries:Int = 0;

  // ---------- mod installer (GameBanana -> mods folder)

  public var installing:Bool = false;
  public var lastPctSent:Int = -1;

  public var modPage:String = "";
  public var manualParts:Array<Dynamic> = [];
  public var copyBtn:Dynamic = null;
  public var openBtn:Dynamic = null;
  public var manualLeaveBtn:Dynamic = null;

  /** every auto install way failed: tell them why, show the link with COPY LINK / OPEN PAGE / LEAVE */
  /** phones (iPhone mostly) block mod scripts from saving files, so installing cant work there */
  public var writeOk:Int = -1; // -1 = not checked yet

  public var gbName:String = "";

  // ---------- iPhone: the game blocks mods from saving files, an Apple Shortcut does the unzipping instead

  public var SHORTCUT_LINK:String = "https://www.icloud.com/shortcuts/cdbeb3286fbb4c83a82fb8dcd0f135d2"; // iCloud link to add the Shortcut
  public var shortcutPending:Dynamic = null; // {mod, url}
  public var scInstallBtn:Dynamic = null;
  public var scDoneBtn:Dynamic = null;
  public var scGetBtn:Dynamic = null;
  public var scSkipBtn:Dynamic = null;

  // ------------------------------------------------------------------ lobbies
  // PLAY opens a list of public lobbies (host, device, language, mode, players, matching mods).
  // inside a lobby: ur mods (+ who else has them), settings (host only), chat, players, START.
  // ranked stays a random queue (RANKED button on the list = the old mode screen).

  public var lbIntent:Dynamic = null; // {create:true} or {join:"CODE"}
  public var lbList:Array<Dynamic> = [];
  public var lbFirst:Int = 0; // first row shown
  public var lbDragAcc:Float = 0;
  public var lbPollT:Float = 0;
  public var lbOnlyMatching:Bool = false;
  public var lbNote:String = ""; // message to show on the list (lobby closed etc)
  public var lbStatus:Dynamic = null;
  public var lbCreateBtn:Dynamic = null;
  public var lbCodeBtn:Dynamic = null;
  public var lbRankedBtn:Dynamic = null;
  public var lbFilterBtn:Dynamic = null;
  public var lbRows:Array<Dynamic> = []; // {join, code, full}
  public var lbDyn:Array<Dynamic> = []; // parts that get rebuilt
  public var LB_ROW_H:Float = 112;
  public var LB_TOP:Float = 98;
  public var LB_SHOW:Int = 4;

  // inside a lobby
  public var lbData:Dynamic = null; // last "lobby" message
  public var lbChat:Array<Dynamic> = [];
  public var lbIsHost:Bool = false;
  public var lbModFirst:Int = 0;
  public var lbChatDyn:Array<Dynamic> = [];
  public var lbStartBtn:Dynamic = null;
  public var lbChatBar:Dynamic = null;
  public var lbModUp:Dynamic = null;
  public var lbModDown:Dynamic = null;
  public var lbArrows:Array<Dynamic> = []; // {btn, what, dir}
  public var modInfoCache:Array<Dynamic> = null;

  // ------------------------------------------------------------------ private rooms

  public var privateAction:Dynamic = null; // message to send once connected
  public var privateParts:Array<Dynamic> = [];
  public var privateSel:Int = 0;
  public var createBtn:Dynamic = null;
  public var joinBtn:Dynamic = null;
  public var codeText:Dynamic = null;
  public var copyCodeBtn:Dynamic = null;
  public var myRoomCode:String = null; // code of the room im hosting, sent again if i reconnect
  public var lobbyCode:String = null; // code of the room i joined (not mine)
  public var lobbyPlayers:Array<String> = [];
  public var startRoomBtn:Dynamic = null;

  // ---------- labels that sit on a colored box (box follows the label: visible, alpha, clicks)
  public var boxPairs:Array<Dynamic> = [];
  public var codeBox:Dynamic = null;
  public var lobbyFrameParts:Array<Dynamic> = [];

  // ------------------------------------------------------------------ announcements (from the owner)

  public var lastAnnId:String = "";
  public var pendingAnn:String = null;
  public var myServerName:String = null;

  // ------------------------------------------------------------------ invites (a friend wants to play)

  public var inviteOpen:Bool = false;
  public var invParts:Array<Dynamic> = [];
  public var invJoin:Dynamic = null;
  public var invNo:Dynamic = null;
  public var invCode:String = "";
  public var joinCode:String = null; // join this room as soon as the private screen opens
  public var joinFriendName:String = null; // join this friends room (from FRIENDS > JOIN)
  public var fJoinBtn:Dynamic = null;
  public var inviteTarget:String = null; // invite this friend as soon as my room is made

  public var invKind:String = "room";
  public var invFrom:String = null;

  // ------------------------------------------------------------------ friends

  public var friendList:Array<Dynamic> = [];
  public var friendRows:Array<Dynamic> = [];
  public var friendSel:Int = 0;
  public var friendScroll:Int = 0;
  public var friendTimer:Float = 0;
  public var friendsStatusText:Dynamic = null;
  public var fAddBtn:Dynamic = null;
  public var fRemoveBtn:Dynamic = null;
  public var fInviteBtn:Dynamic = null;
  public var fWatchBtn:Dynamic = null;
  public var FRIEND_ROWS:Int = 8;
  public var friendCards:Array<Dynamic> = [];
  public var friendBtnBoxes:Array<Dynamic> = [];
  public var fChatBtn:Dynamic = null;
  public var specTarget:String = null;
  /** server time in ms (scripts cant use Date) + seconds since we got it */
  public var serverClockMs:Float = 0;
  public var serverClockAge:Float = 0;
  public var specReturn:String = "friends"; // where back goes from spectating

  public var friendView:String = "friends"; // or "requests"
  public var requestList:Array<Dynamic> = [];
  public var requestCount:Int = 0;
  public var tabFriends:Dynamic = null;
  public var tabRequests:Dynamic = null;
  public var fAcceptBtn:Dynamic = null;
  public var fDeclineBtn:Dynamic = null;

  // ------------------------------------------------------------------ ranks (leaderboard)

  public var ranksText:Dynamic = null;
  public var ranksMeText:Dynamic = null;
  public var ranksTimer:Float = 0;
  public var ranksBusy:Bool = false;

  // ---------- ranks list
  public var RANKS_PANEL_Y:Float = 96;
  public var RANKS_PANEL_H:Float = 372;
  public var RANKS_ROW_H:Float = 40;
  public var RANKS_BLUE:Int = 0xFF4485FE; // the PLAY button's blue
  public var ranksPanel:Dynamic = null;
  public var ranksTrack:Dynamic = null;
  public var ranksThumb:Dynamic = null;
  public var ranksPanelX:Float = 0;
  public var ranksPanelW:Float = 0;
  public var ranksRows:Array<Dynamic> = [];
  public var ranksScroll:Float = 0;
  public var ranksDragY:Float = -1;

  // ------------------------------------------------------------------ spectating

  public var specInfo:Dynamic = null;
  public var specLeft:Dynamic = null;
  public var specRight:Dynamic = null;
  public var specStatus:Dynamic = null;
  public var specA:String = "";
  public var specB:String = "";
  public var specDataA:Dynamic = null; // {score, misses, acc, combo} for specA
  public var specDataB:Dynamic = null;
  public var specWinsA:Int = 0;
  public var specWinsB:Int = 0;
  public var specSong:String = "";
  public var specSeries:String = "";

  // watching the real song: the spectator loads the same song with botplay on both sides, scores on top
  public var specPick:Dynamic = null;
  public var specWatching:Bool = false;
  public var specResume:Bool = false; // coming back from watching a song: keep the names + scores
  public var specReadyA:Bool = false;
  public var specReadyB:Bool = false;
  public var specHud:Dynamic = null;
  public var specNote:String = "";
  public var specJustWatched:Bool = false;
  public var specCharA:String = null; // what specA (bf side) picked
  public var specCharB:String = null; // already watched this song (dont open it again till a new song is picked)

  // ---------- spectating a song from a mod u dont have: download + install it, then watch

  public var specInstalling:Bool = false;
  public var specAfterInstall:Bool = false;

  // ------------------------------------------------------------------ best of 3 + ranked results

  public var lastRound:Dynamic = null;
  public var nextRoundTime:Float = -1;
  public var rankLine:String = "";
  public var resultsTitle:Dynamic = null;
  public var oppProfile:Dynamic = null;
  public var matchRanked:Bool = false;

  // ------------------------------------------------------------------ play mode screen (normal / best of 3 + matching mods)

  public var modeNormalBtn:Dynamic = null;
  public var modeBo3Btn:Dynamic = null;
  public var modeCheck:Dynamic = null;
  public var modeCheckText:Dynamic = null;
  public var modeInfo:Dynamic = null;
  public var modeSel:Int = 0;

  /** my mods as simple names (same mod = same name on everyones game, whatever the folder is called) */
  public var modKeyCache:Array<String> = null;

  public var modeBoxes:Array<Dynamic> = [];
  public var modeDesc:Dynamic = null;
  public var MODE_DESCS:Array<String> = ["1 song, best accuracy wins", "first to win 2 songs", "3 or 4 players take turns singing, best accuracy wins"];

  public var modePartyBtn:Dynamic = null;

  // ---------- freeplay with only the mods we both have

  public var filteredFreeplay:Dynamic = null;

  // ------------------------------------------------------------------ what device are u on (asked once)

  public var deviceOpen:Bool = false;
  public var devParts:Array<Dynamic> = [];
  public var devPc:Dynamic = null;
  public var devIphone:Dynamic = null;
  public var devAndroid:Dynamic = null;
  public var devGet:Dynamic = null;
  public var devOk:Dynamic = null;

  // ------------------------------------------------------------------ chat with friends

  public var chatWith:String = null;
  public var chatMsgs:Array<Dynamic> = [];
  public var chatSprites:Array<Dynamic> = [];
  public var chatScroll:Float = 0; // pixels scrolled up from the newest message
  public var chatMaxScroll:Float = 0;
  public var chatTitle:Dynamic = null;
  public var chatTypeBox:Dynamic = null;
  public var chatTypeText:Dynamic = null;
  public var chatStickerBtn:Dynamic = null;
  public var chatSendBtn:Dynamic = null;
  public var chatSendBox:Dynamic = null;
  public var chatSendBaseY:Float = 0;
  public var chatSendLblY:Float = 0;
  public var CHAT_BLUE:Int = 0xFF73BCE8; // the boyfriend sticker's blue
  public var chatUp:Dynamic = null;
  public var chatDown:Dynamic = null;
  public var chatDraft:String = "";
  public var chatDraftSticker:String = null;
  public var chatDraftPreview:Dynamic = null;
  public var chatStatus:Dynamic = null;
  public var chatReportBtn:Dynamic = null;
  public var chatGlobal:Bool = false; // true = the global chat (everyone)

  // ---------- global chat languages (the button top right switches between them)
  public var CHAT_LANGS:Array<String> = ["en", "es", "ru"];
  public var CHAT_LANG_NAMES:Array<String> = ["English", "Español", "Русский"];
  public var chatLangBox:Dynamic = null;
  public var chatLangText:Dynamic = null;
  public var CHAT_TOP:Float = 70;
  public var CHAT_BOTTOM:Float = 470; // the typing bar goes right under this, and everything has to stay above ~595
  public var chatPickerOpen:Bool = false;
  public var chatPickerParts:Array<Dynamic> = [];
  public var chatPickerItems:Array<Dynamic> = [];
  public var chatPickerPage:Int = 0;
  public var chatPickerPrev:Dynamic = null;
  public var chatPickerNext:Dynamic = null;
  public var chatPickerClose:Dynamic = null;
  public var CHAT_PICK_COLS:Int = 6;
  public var CHAT_PICK_ROWS:Int = 3;

  public var chatPickerBox:Dynamic = null;

  public var chatNameHits:Array<Dynamic> = [];

  // ------------------------------------------------------------------ after a match: who u played (tap a name: add friend / report)

  public var playedNames:Array<Dynamic> = []; // FlxTexts with the names
  public var cardOpen:Bool = false;
  public var cardParts:Array<Dynamic> = [];
  public var cardBtns:Array<Dynamic> = []; // {t, id}
  public var cardName:String = null;
  public var cardMsg:Dynamic = null; // the message that was tapped in global chat (menu: reply, copy, add, report)
  public var cardSent:Array<String> = []; // dont report the same person twice per match

  // ------------------------------------------------------------------ 3-4 player party
  // turns: every time the chart switches side (opponent part -> player part) its the next players turn.
  // with 4 players: P1 P2 P3 P4 P1 ... (P1 + P3 sing opponent parts, P2 + P4 sing player parts)

  public var party:Bool = false;
  public var mySlot:Int = 0;
  public var partyN:Int = 2;
  public var partyNames:Array<String> = [];
  public var partyPfps:Array<String> = [];
  public var pScore:Array<Int> = [];
  public var pMiss:Array<Int> = [];
  public var pAcc:Array<String> = [];
  public var pDone:Array<Bool> = [];
  public var pLeft:Array<Bool> = [];
  public var pReady:Array<Bool> = [];
  public var pRematch:Array<Bool> = [];
  public var pPickOk:Array<Bool> = [];
  public var turnStarts:Array<Float> = []; // song time where each turn starts
  public var laneOfSlot:Array<Dynamic> = []; // "me", "opp", 0 or 1 (extra lanes)
  public var extraNotes:Array<Dynamic> = [[], []];
  public var extraLanes:Array<Dynamic> = [];
  public var extraSlots:Array<Int> = [];
  public var extrasOk:Bool = false;
  public var partyChars:Array<Dynamic> = [null, null, null, null];
  public var lastSing:Array<Float> = [0, 0, 0, 0];
  public var singByUs:Bool = false; // we made the characters sing by slot (normal singing turned off)

  public var partySending:Bool = false;

  // ------------------------------------------------------------------ profile (ur picture in a frame = ur account)

  public var PFP_LIST:Array<String> = [
    "default1", "default2", "default3", "boyfriend", "girlfriend", "dad", "mom", "pico", "darnell", "nene", "tankman", "otis", "sky", "bambi", "beta", "bob", "carol", "dave", "garcello", "hex", "jads", "kids", "nonsense", "pink", "qt", "red", "ron", "servente", "sunky", "whitty", "bfbutbad"
  ];

  // ---------- custom profile picture (kept on this device + uploaded to the server so others can see it)
  public var CUSTOM_PFP_MAX_BYTES:Int = 1048576; // 1 MB
  public var CUSTOM_PFP_MAX_SIDE:Int = 1500;
  public var customPfpGraphic:Dynamic = null;
  public var customPfpTried:Bool = false;
  public var pickingPfp:Bool = false;
  public var CUSTOM_ANIM_MAX_BYTES:Int = 5242880; // gif / webp, 5 MB
  public var FRAME_SIDE:Int = 192; // moving pictures: must match the server

  // ---------- other peoples custom pictures
  public var remotePfps:Array<Dynamic> = []; // {id, g}
  public var pfpWaiting:Array<Dynamic> = []; // {id, spr} sprites waiting for a download
  public var pfpBusy:Array<String> = []; // downloading now
  public var pfpFailed:Array<Dynamic> = []; // {id, at}
  public var pfpUploadedAs:String = ""; // name we already uploaded for since the game opened

  public var convertingPfp:Bool = false;
  public var acctProfile:Dynamic = null; // last profile from the server
  public var frameSpr:Dynamic = null;
  public var frameName:Dynamic = null;
  public var profBtns:Array<Dynamic> = []; // {t:FlxText, id:String}
  public var profStatus:Dynamic = null;
  public var profInfo:Dynamic = null;
  public var profPrev:Dynamic = null;
  public var profNext:Dynamic = null;
  public var profFrame:Dynamic = null;
  public var profIcon:Dynamic = null;
  public var profName:Dynamic = null;
  public var profSel:Int = 0;
  public var profCustomBox:Dynamic = null;
  public var profCustomBtn:Dynamic = null;
  public var profSaveBox:Dynamic = null;
  public var profSaveBtn:Dynamic = null;
  public var profPendingPfp:String = null; // picked but not saved yet (null = nothing changed)
  public var bgPreview:Int = -1; // background color being tried on the profile screen (-1 = the saved one)

  // ------------------------------------------------------------------ botplay check (pc)
  // any file or folder in mods with "botplay" in its name gets turned off (scripts emptied, a .off backup is kept)

  public var botplayScanned:Bool = false;
  public var botplayDisabled:Array<String> = [];
  public var botplayNeedsRestart:Bool = false;
  public var botFlagged:Bool = false;
  public var SCRIPT_EXTS:Array<String> = [".hxc", ".hx", ".hscript", ".lua", ".hxs"];

  // ------------------------------------------------------------------ private room modifiers + in song stuff

  public var roomRules:Dynamic = {sudden: false, fast: false, sick: false};
  public var matchRules:Dynamic = null;
  public var ruleTexts:Array<Dynamic> = [];
  public var suddenDead:Bool = false;
  public var keyHintTime:Float = -1;
  public var keyHintTexts:Array<Dynamic> = [];
  public var keyHintTick:Float = 0;

  // ------------------------------------------------------------------ background color (online menus only)

  public var BG_NAMES:Array<String> = ["NORMAL", "PINK", "BLUE", "PURPLE", "GREEN", "RED", "ORANGE", "CYAN", "GRAY"];
  public var BG_TINTS:Array<Int> = [0, 0xFFFF9AD5, 0xFF6FA8FF, 0xFFB57BFF, 0xFF7CE38A, 0xFFFF6B6B, 0xFFFFA347, 0xFF5FE3E3, 0xFF9A9A9A];
  public var bgSprite:Dynamic = null;



  // ---------- player info card (owner)

  public var infoOpen:Bool = false;
  public var infoParts:Array<Dynamic> = [];
  public var infoName:String = null;
  public var infoText:Dynamic = null;
  public var infoMsgBtn:Dynamic = null;
  public var infoPassBtn:Dynamic = null;
  public var infoRankBtn:Dynamic = null;
  public var infoEndBtn:Dynamic = null;
  public var infoCloseBtn:Dynamic = null;
  public var infoBanBtn:Dynamic = null;
  public var infoMuteBtn:Dynamic = null;
  public var infoUnmuteBtn:Dynamic = null;
  public var infoBadgeBtn:Dynamic = null;
  public var infoRatingBtn:Dynamic = null;
  public var infoRenameBtn:Dynamic = null;
  public var infoDeleteBtn:Dynamic = null;
  public var infoTimeoutBtn:Dynamic = null;
  public var infoUntimeBtn:Dynamic = null;
  public var infoExtra:String = "";

  public var lastInfo:Dynamic = null;

  // ---------- owner: SERVER page (matches / stats / reports / settings)

  public var osPage:String = "matches";
  public var osRows:Array<Dynamic> = [];
  public var osData:Array<Dynamic> = [];
  public var osSel:Int = 0;
  public var osTimer:Float = 0;
  public var osText:Dynamic = null;
  public var osStatus:Dynamic = null;
  public var osTabs:Array<Dynamic> = [];
  public var osBtnA:Dynamic = null;
  public var osBtnB:Dynamic = null;
  public var osBtnC:Dynamic = null;
  public var osSettings:Dynamic = null;
  public var OS_ROWS:Int = 10;
  public var osOff:Int = 0;

  // ------------------------------------------------------------------ real opponent arrows

  public var remoteNotes:Array<Dynamic> = [];
  public var oppMuted:Bool = false;
  public var opponentAcc:String = "100";
  public var opponentCombo:Int = 0;

  public var arrowScanTimer:Float = 0;


  // ------------------------------------------------------------------ owner tools (owner build only)
  // the server only lets OWNER accounts do this, so the buttons alone cant do anything

  public var amOwner:Bool = false;
  public var lastPing:Int = 0;
  public var ownerPlayers:Array<Dynamic> = [];
  public var ownerAll:Array<Dynamic> = []; // everyone, before the filter/search
  public var ownerEntries:Array<Dynamic> = []; // what the list shows {name, state: "online"/"offline"/"banned", status}
  public var ownerRows:Array<Dynamic> = []; // the text lines on screen
  public var ownerSel:Int = 0;
  public var ownerScroll:Int = 0;
  public var ownerTimer:Float = 0;
  public var ownerClock:Float = 0;
  public var ownerStatusText:Dynamic = null;
  public var ownerStatsText:Dynamic = null;
  public var ownerLogText:Dynamic = null;
  public var kickBtn:Dynamic = null;
  public var banBtn:Dynamic = null;
  public var unbanBtn:Dynamic = null;
  public var upBtn:Dynamic = null;
  public var downBtn:Dynamic = null;
  public var filterBtn:Dynamic = null;
  public var searchBtn:Dynamic = null;
  public var copyNameBtn:Dynamic = null;
  public var kickAllBtn:Dynamic = null;
  public var announceBtn:Dynamic = null;
  public var infoBtn:Dynamic = null;
  public var serverBtn:Dynamic = null;
  public var OWNER_ROWS:Int = 11;
  public var OWNER_FILTERS:Array<String> = ["ALL", "ONLINE", "OFFLINE", "BANNED"];
  public var ownerFilter:Int = 0;
  public var ownerSearch:String = "";
  public var ownerLog:Array<Dynamic> = []; // {msg, at}
  public var ownerPrevOnline:Array<String> = null;
  public var ownerPrevAccounts:Array<String> = null;
  public var ownerConfirm:String = ""; // action waiting for a second press
  public var ownerConfirmTime:Float = 0;

  public var vsTimer:Float = 0;

  public var healthView:Dynamic = null;

  /** dad side: show the health bar from dad's point of view */
  public var shownShare:Float = 1.0;

  public var leaveAsk:Bool = false;
  public var leaveParts:Array<Dynamic> = [];
  public var leaveYes:Dynamic = null;
  public var leaveNo:Dynamic = null;

  // ------------------------------------------------------------------ stickers (emotes in a match)

  public var STICKER_FALLBACK:Array<String> = [
    "bfSticker1", "bfSticker2", "bfSticker3", "dadSticker1", "dadSticker2", "dadSticker3", "gfSticker1", "gfSticker2", "gfSticker3",
    "momSticker1", "momSticker2", "momSticker3", "monsterSticker1", "monsterSticker2", "monsterSticker3", "picoSticker1", "picoSticker2",
    "picoSticker3"
  ];
  public var STICKER_FALLBACK2:Array<String> = [
    "alucardSticker1", "alucardSticker2", "cassandraSticker1", "cassandraSticker2", "cassandraSticker3", "cyclopsSticker1",
    "cyclopsSticker2", "dadSticker1", "dadSticker2", "dadSticker3", "darnellSticker1", "darnellSticker2", "darnellSticker3", "miscSticker1",
    "miscSticker2", "miscSticker3", "miscSticker4", "miscSticker5", "neneSticker1", "neneSticker2", "neneSticker3", "picoSticker1",
    "picoSticker2", "picoSticker3", "someDeadGuySticker1", "someDeadGuySticker2"
  ];
  public var STICKER_CELL:Int = 78;
  public var STICKER_COOLDOWN:Float = 1.5;
  public var STICKER_SHOW:Float = 2.6;

  public var stickerCam:Dynamic = null; // button, panel, bubbles
  public var stickerUp:Dynamic = null;
  public var stickerDown:Dynamic = null;
  public var listX:Float = 0; // the scrolling area inside the panel
  public var listY:Float = 0;
  public var listH:Float = 0;
  public var stickerBtn:Dynamic = null;
  public var stickerPanel:Dynamic = null;
  public var stickerBar:Dynamic = null;
  public var stickerItems:Array<Dynamic> = []; // {spr, path}
  public var stickerPaths:Array<String> = null;
  public var stickerOpen:Bool = false;
  public var stickerScroll:Float = 0;
  public var stickerMaxScroll:Float = 0;
  public var stickerDragY:Float = -1;
  public var stickerDragStart:Float = 0;
  public var stickerDragged:Bool = false;
  public var stickerWait:Float = 0;
  public var stickerBubbles:Array<Dynamic> = []; // {box, spr, life, mine}
  public var origBf:Dynamic = null;
  public var origDad:Dynamic = null;
  public var panelX:Float = 0;
  public var panelY:Float = 0;
  public var panelW:Int = 0;
  public var panelH:Int = 0;

  // ---------- emotes in a match: button left of the sticker button, tap = little list of ur emotes,
  // pick one = it dances over ur side for both players

  public var emoteBtn:Dynamic = null;
  public var emotePanel:Dynamic = null;
  public var emoteItems:Array<Dynamic> = []; // {spr, id}
  public var emoteOpen:Bool = false;
  public var emoteWait:Float = 0;
  public var emoteShows:Array<Dynamic> = []; // {spr, life, mine}
  public var emoteHint:Dynamic = null;

  public var rematchBtn:Dynamic = null;
  public var leaveBtn:Dynamic = null;
  public var rematchBox:Dynamic = null;
  public var leaveBox:Dynamic = null;
  public var resultsTitleBox:Dynamic = null;
  public var resultFrames:Array<Dynamic> = []; // {spr, name} tap = add / report
  public var rematchMe:Bool = false;
  public var rematchOpp:Bool = false;
  public var canRematch:Bool = false;
  public var resultsBody:String = "";

  // ---------- the other parts of the mod (each file is its own script)
  public var M_Network:FNFOnlineNetwork = null;
  public var M_Screens:FNFOnlineScreens = null;
  public var M_Screens2:FNFOnlineScreens2 = null;
  public var M_Screens3:FNFOnlineScreens3 = null;
  public var M_Songs:FNFOnlineSongs = null;
  public var M_Lobbies:FNFOnlineLobbies = null;
  public var M_Spectate:FNFOnlineSpectate = null;
  public var M_Chat:FNFOnlineChat = null;
  public var M_Profile:FNFOnlineProfile = null;
  public var M_Colors:FNFOnlineColors = null;
  public var M_Owner:FNFOnlineOwner = null;
  public var M_Stickers:FNFOnlineStickers = null;

  /** finds all the parts and connects them to each other (runs first thing when the mod loads) */
  public function linkAll():Void
  @:privateAccess
  {
    M_Network = new FNFOnlineNetwork();
    M_Screens = new FNFOnlineScreens();
    M_Screens2 = new FNFOnlineScreens2();
    M_Screens3 = new FNFOnlineScreens3();
    M_Songs = new FNFOnlineSongs();
    M_Lobbies = new FNFOnlineLobbies();
    M_Spectate = new FNFOnlineSpectate();
    M_Chat = new FNFOnlineChat();
    M_Profile = new FNFOnlineProfile();
    M_Colors = new FNFOnlineColors();
    M_Owner = new FNFOnlineOwner();
    M_Stickers = new FNFOnlineStickers();
    M_Network.linkUp();
    M_Screens.linkUp();
    M_Screens2.linkUp();
    M_Screens3.linkUp();
    M_Songs.linkUp();
    M_Lobbies.linkUp();
    M_Spectate.linkUp();
    M_Chat.linkUp();
    M_Profile.linkUp();
    M_Colors.linkUp();
    M_Owner.linkUp();
    M_Stickers.linkUp();
  }


  /** the one running instance, so the other parts can find it */
  public static var instance:FNFOnline;

  public function new()
  @:privateAccess
  {
    super("FNFOnline");
    instance = this;
  }

  /** the admin build is the same mod with more stuff. if both are on, this one turns itself off */
  public function adminBuildLoaded():Bool
  @:privateAccess
  {
    try
    {
      if (ModuleHandler.getModule("FNFOnlineAdmin") != null)
      {
        active = false;
        return true;
      }
    }
    catch (e:Dynamic) {}
    return false;
  }

  override public function onCreate(event:ScriptEvent)
  @:privateAccess
  {
    linkAll();
    super.onCreate(event);
    if (adminBuildLoaded()) return;
    // spectating + installed the mod they were playing: keep spectating after the reload
    try
    {
      M_Network.getName();
      var sc = save.data.specCarry;
      if (sc != null)
      {
        save.data.specCarry = null;
        save.flush();
        sid = sc.sid;
        connected = sid != null;
        specTarget = sc.target;
        specReturn = sc.ret != null ? "" + sc.ret : "friends";
        specAfterInstall = true;
      }
    }
    catch (e:Dynamic) {}
    // the game reloads all mods (and this script) after installing one, pick up where we left off
    try
    {
      M_Network.getName();
      var carry = save.data.carry;
      if (carry != null)
      {
        save.data.carry = null;
        save.flush();
        sid = carry.sid;
        connected = sid != null;
        match = carry.match;
        pick = carry.pick;
        if (carry.shortcut != null) shortcutPending = carry.shortcut;
        matchActive = true;
        matched = true;
        resumeAfterInstall = true;
      }
    }
    catch (e:Dynamic) {}
  }

  // ------------------------------------------------------------------ state hooks

  override public function onStateCreate(event:ScriptEvent)
  @:privateAccess
  {
    super.onStateCreate(event);
    if (adminBuildLoaded()) return;
    var st = FlxG.state;
    try
    {
      if (charRestore != null && ((onlineState != null && st == onlineState) || Std.isOfType(st, MainMenuState))) M_Screens2.restoreChartChars();
    }
    catch (e:Dynamic) {}

    if (onlineState != null && st == onlineState)
    {
      M_Screens.buildScreen();
      return;
    }

    if (picking) pickStateAge = 0;

    if (Std.isOfType(st, MainMenuState))
    {
      // never let the ONLINE button break the main menu (coming back from options etc)
      try
      {
        M_Network.addMenuButton(st);
      }
      catch (e:Dynamic)
      {
        trace("FNFOnline: couldnt add the ONLINE button: " + e);
        try
        {
          var errTxt = new FlxText(10, FlxG.height - 70, FlxG.width - 20, "ONLINE button error: " + e, 18);
          errTxt.color = 0xFFFF4444;
          errTxt.scrollFactor.set(0, 0);
          st.add(errTxt);
        }
        catch (e2:Dynamic) {}
      }
    }

    // left the match some other way (pause menu exit, backing out of freeplay etc)
    if (matchActive && !goingToResults && !picking && Std.isOfType(st, MainMenuState))
    {
      M_Stickers.leaveMatch();
    }
  }

  override public function onUpdate(event:UpdateScriptEvent)
  @:privateAccess
  {
    super.onUpdate(event);

    M_Network.keepMenuSlotSafe();

    serverClockAge += event.elapsed;
    try
    {
      M_Network.patchTitleLogo();
    }
    catch (e:Dynamic) {}
    M_Network.updateNet(event.elapsed);
    if (specWatching && PlayState.instance != null)
    {
      // spectators: the players emotes fade out like for the players
      try
      {
        emoteBtn = null;
        M_Stickers.updateEmotes(PlayState.instance, event.elapsed);
      }
      catch (e:Dynamic) {}
    }
    try
    {
      M_Network.updateDeadFreeplay(event.elapsed);
    }
    catch (e:Dynamic)
    {
      deadFreeplay = null;
    }
    try
    {
      M_Screens3.updateLaunch(event.elapsed);
    }
    catch (e:Dynamic)
    {
      launchTime = -1;
    }
    if (picking)
    {
      try
      {
        M_Songs.updatePicking(event.elapsed);
      }
      catch (e:Dynamic)
      {
        // a broken timer text must never stop the connection
        pickTimerText = null;
        pickHost = null;
      }
    }
    if (resumeAfterInstall)
    {
      resumeAfterInstall = false;
      M_Songs.finishInstall();
    }
    if (specAfterInstall)
    {
      specAfterInstall = false;
      M_Network.goScreen("spec");
    }

    // any way of leaving the home screen that didnt go through goScreen: stop its tweens
    if (homeAnimSprites.length > 0 && (onlineState == null || FlxG.state != onlineState || screenName != "menu"))
    {
      M_Screens.killHomeTweens();
    }

    if (onlineState != null && FlxG.state == onlineState)
    {
      M_Screens.updateScreen(event.elapsed);
    }
    else if (inMatch && Std.isOfType(FlxG.state, PlayState))
    {
      M_Owner.updatePlay(event.elapsed);
    }
  }

  override public function onSongSelected(event:CapsuleScriptEvent)
  @:privateAccess
  {
    super.onSongSelected(event);
    if (!picking) return;
    picking = false;
    M_Songs.stopPickTimer();

    var songId:Dynamic = null;
    try
    {
      songId = event.capsule.freeplayData.data.id;
    }
    catch (e:Dynamic) {}
    if (songId == null)
    {
      // random capsule etc, just pick again
      // random capsule etc: open freeplay again, the timer keeps going
      M_Network.later(0.1, function(t:Dynamic) {
        M_Songs.goPick(true);
      });
      return;
    }

    pick = {
      song: songId,
      diff: event.difficultyId,
      variation: event.variationId,
      mod: M_Songs.findModForSong(songId)
    };
    pick.name = M_Songs.songDisplayName(pick);
    M_Network.relay({type: "pick", song: pick.song, diff: pick.diff, variation: pick.variation, mod: pick.mod, name: pick.name});
    waitText0 = "u picked " + songId + " (" + pick.diff + ")\nwaiting for " + match.opponent + "...";
    // leave freeplay right away so it doesnt start the song by itself
    M_Network.goScreen("wait");
  }

  override public function onNoteHit(event:HitNoteScriptEvent)
  @:privateAccess
  {
    super.onNoteHit(event);
    if (!inMatch || event.note == null) return;
    var mine = false;
    try
    {
      mine = event.note.noteData.getMustHitNote();
    }
    catch (e:Dynamic) {}
    if (party) M_Profile.partySing(mine ? mySlot : M_Profile.slotForTime(event.note.strumTime), event.note.direction, false);
    if (mine)
    {
      if (allowedToStart) M_Network.relay({type: "n", t: event.note.strumTime, d: event.note.direction, m: 0});
      if (allowedToStart && M_Colors.ruleOn(matchRules, "sick"))
      {
        var j = "sick";
        try
        {
          j = "" + event.judgement;
        }
        catch (e:Dynamic) {}
        if (j != "sick" && j != "null") M_Colors.suddenDeath("SICK ONLY: u got a " + j.toUpperCase());
      }
      return;
    }
    // the bot wants to hit an opponent note: dont, wait for what the real player did
    if (M_Owner.realArrows()) event.cancel();
  }

  override public function onNoteMiss(event:NoteScriptEvent)
  @:privateAccess
  {
    super.onNoteMiss(event);
    if (!inMatch || !allowedToStart || event.note == null) return;
    var mine = false;
    try
    {
      mine = event.note.noteData.getMustHitNote();
    }
    catch (e:Dynamic) {}
    if (mine)
    {
      if (party) M_Profile.partySing(mySlot, event.note.direction, true);
      M_Network.relay({type: "n", t: event.note.strumTime, d: event.note.direction, m: 1});
      if (M_Colors.ruleOn(matchRules, "sudden") || M_Colors.ruleOn(matchRules, "sick")) M_Colors.suddenDeath("SUDDEN DEATH: u missed");
    }
  }

  // ------------------------------------------------------------------ gameplay

  override public function onBeatHit(event:SongTimeScriptEvent)
  @:privateAccess
  {
    super.onBeatHit(event);
    if (party && inMatch)
    {
      try
      {
        M_Profile.partyBeat();
      }
      catch (e:Dynamic) {}
    }
  }

  override public function onSongLoaded(event:SongLoadScriptEvent)
  @:privateAccess
  {
    super.onSongLoaded(event);
    if (inMatch && party)
    {
      try
      {
        M_Profile.partySplit(event);
      }
      catch (e:Dynamic)
      {
        trace("FNFOnline: couldnt split the chart: " + e);
      }
      return;
    }
    if (!inMatch || !swapped) return;

    // dad side: flip every note to the other strumline, on copies so the real chart stays clean
    var flipped:Array<Dynamic> = [];
    for (note in (event.notes : Array<Dynamic>))
    {
      var c:Dynamic = note.clone();
      if (c.data >= 0 && c.data < 8) c.data = (c.data + 4) % 8;
      flipped.push(c);
    }
    event.notes = cast flipped;
  }

  override public function onCountdownStart(event:CountdownScriptEvent)
  @:privateAccess
  {
    super.onCountdownStart(event);
    M_Owner.fixBrokenMasks();
    M_Owner.fixMissingProps();
    if (specWatching) M_Spectate.specSetupPlay();
    if (!inMatch) return;
    if (!setupDone) M_Owner.setupPlay();
    if (allowedToStart) return;

    // hold the countdown till both players loaded (and watched their cutscene, if the song has one)
    event.cancel();
    countdownCalls++;
    wantReady = true;
  }

  override public function onPause(event:PauseScriptEvent)
  @:privateAccess
  {
    super.onPause(event);
    if (specWatching)
    {
      // pause while watching = stop watching
      event.cancel();
      specWatching = false;
      specHud = null;
      if (connected) M_Network.send({t: "spectate_stop"});
      var back = specReturn;
      specReturn = "friends";
      M_Network.goScreen(back);
      return;
    }
    if (!inMatch || goingToResults) return;
    // pausing would freeze ur song while theirs keeps going, so online it asks to leave instead
    event.cancel();
    M_Owner.undoPauseUI();
    if (leaveAsk) M_Owner.closeLeaveAsk();
    else M_Owner.openLeaveAsk();
  }

  override public function onSongEnd(event:ScriptEvent)
  @:privateAccess
  {
    super.onSongEnd(event);
    if (specWatching)
    {
      event.cancel();
      M_Spectate.specBack(specSeries + "\nsong over, waiting for the results...");
      return;
    }
    if (!inMatch || goingToResults) return;

    // skip normal results and highscore saving, go to the online results
    event.cancel();
    goingToResults = true;
    finalScore = M_Owner.myScore();
    finalMisses = M_Owner.myMisses();
    M_Network.relay({type: "done", score: finalScore, misses: finalMisses, acc: M_Chat.myAcc(), combo: M_Chat.myCombo()});
    M_Network.send({t: "result", score: finalScore, misses: finalMisses, acc: M_Chat.myAcc()}); // server keeps the best of 3 score
    M_Network.goScreen("results");
  }
}
