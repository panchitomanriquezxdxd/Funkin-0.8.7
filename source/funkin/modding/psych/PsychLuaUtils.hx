package funkin.modding.psych;

#if FEATURE_PSYCH_LUA
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.sound.FlxSound;
import flixel.tweens.FlxEase;
import flixel.tweens.FlxTween;
import flixel.util.FlxColor;
import flixel.util.FlxTimer;
import funkin.play.PlayState;

/**
 * Helpers for the Psych Engine Lua API: the objects a script creates, and how a Psych property path
 * (`boyfriend.x`, `camGame.zoom`, `members[2].alpha`) is turned into something in V-Slice's `PlayState`.
 */
class PsychLuaUtils
{
  // The values scripts return to decide what happens next (the same ones Psych uses).
  public static final Function_Stop:String = '##PSYCHLUA_FUNCTIONSTOP';
  public static final Function_Continue:String = '##PSYCHLUA_FUNCTIONCONTINUE';
  public static final Function_StopLua:String = '##PSYCHLUA_FUNCTIONSTOPLUA';
  public static final Function_StopHScript:String = '##PSYCHLUA_FUNCTIONSTOPHSCRIPT';
  public static final Function_StopAll:String = '##PSYCHLUA_FUNCTIONSTOPALL';

  /**
   * Sprites and texts made by scripts (`makeLuaSprite`, `makeLuaText`), by the tag the script gave them.
   */
  public static final objects:Map<String, FlxSprite> = [];

  /**
   * Variables shared between scripts (`setVar` / `getVar`).
   */
  public static final variables:Map<String, Dynamic> = [];

  public static final tweens:Map<String, FlxTween> = [];

  /**
   * Sounds a script started with a tag (`playSound('name', 1, 'tag')`).
   */
  public static final sounds:Map<String, FlxSound> = [];
  public static final timers:Map<String, FlxTimer> = [];

  /**
   * Psych properties that are called something else in V-Slice's `PlayState`.
   */
  static final PROPERTY_ALIASES:Map<String, String> = [
    'defaultCamZoom' => 'currentCameraZoom',
    'camOther' => 'camCutscene'
  ];

  /**
   * Forget everything the scripts made (when the song ends or is restarted).
   */
  public static function reset():Void
  {
    for (tween in tweens)
      tween.cancel();
    for (timer in timers)
      timer.cancel();
    for (object in objects)
    {
      if (object != null)
      {
        object.kill();
        object.destroy();
      }
    }
    for (sound in sounds)
    {
      if (sound != null)
      {
        sound.stop();
        sound.destroy();
      }
    }
    sounds.clear();
    tweens.clear();
    timers.clear();
    objects.clear();
    variables.clear();
  }

  // ---------------------------------------------------------------------------------------------------------------
  // Properties
  // ---------------------------------------------------------------------------------------------------------------

  /**
   * The object a property path starts with: a sprite of the script, a character, a camera or the `PlayState` itself.
   */
  public static function resolve(name:String):Dynamic
  {
    var game:Null<PlayState> = PlayState.instance;
    if (game == null) return null;

    if (objects.exists(name)) return objects.get(name);

    switch (name)
    {
      case 'boyfriend' | 'bf':
        return game.currentStage?.getBoyfriend();
      case 'dad' | 'opponent':
        return game.currentStage?.getDad();
      case 'gf' | 'girlfriend':
        return game.currentStage?.getGirlfriend();
      case 'game' | 'PlayState':
        return game;
      case 'camGame':
        return game.camGame;
      case 'camHUD':
        return game.camHUD;
      case 'camOther':
        return game.camCutscene;
      case 'healthBar':
        return game.healthBar;
      case 'iconP1':
        return game.iconP1;
      case 'iconP2':
        return game.iconP2;
      case 'playerStrums' | 'playerStrumline':
        return game.playerStrumline;
      case 'opponentStrums' | 'opponentStrumline':
        return game.opponentStrumline;
      default:
        return null;
    }
  }

  /**
   * Read a property, like `getProperty('boyfriend.x')` or `getProperty('health')`.
   */
  public static function getProperty(path:String):Dynamic
  {
    var parts:Array<String> = path.split('.');
    var current:Dynamic = rootFor(parts[0]);
    var start:Int = 0;

    // A single name (`health`, `defaultCamZoom`) is a property of the PlayState.
    if (current == null)
    {
      current = PlayState.instance;
      start = 0;
    }
    else
      start = 1;

    for (i in start...parts.length)
    {
      if (current == null) return null;
      current = getSegment(current, parts[i], i == 0);
    }
    return current;
  }

  /**
   * Change a property, like `setProperty('boyfriend.alpha', 0.5)`.
   */
  public static function setProperty(path:String, value:Dynamic):Bool
  {
    var parts:Array<String> = path.split('.');
    var current:Dynamic = rootFor(parts[0]);
    var start:Int = 1;

    if (current == null)
    {
      current = PlayState.instance;
      start = 0;
    }
    if (current == null) return false;

    for (i in start...(parts.length - 1))
    {
      current = getSegment(current, parts[i], i == 0);
      if (current == null) return false;
    }

    var last:String = parts[parts.length - 1];
    var open:Int = last.indexOf('[');
    if (open >= 0)
    {
      var holder:Dynamic = getSegment(current, last.substr(0, open), false);
      var index:Int = Std.parseInt(last.substring(open + 1, last.indexOf(']')));
      if (holder == null) return false;
      holder[index] = value;
      return true;
    }

    Reflect.setProperty(current, (start == 0 && parts.length == 1) ? alias(last) : last, value);
    return true;
  }

  /**
   * Read a static property of a class, like `getPropertyFromClass('flixel.FlxG', 'width')`.
   */
  public static function getFromClass(className:String, field:String):Dynamic
  {
    var cls:Null<Class<Dynamic>> = classNamed(className);
    if (cls == null) return null;

    var current:Dynamic = cls;
    for (part in field.split('.'))
    {
      if (current == null) return null;
      current = getSegment(current, part, false);
    }
    return current;
  }

  public static function setOnClass(className:String, field:String, value:Dynamic):Bool
  {
    var cls:Null<Class<Dynamic>> = classNamed(className);
    if (cls == null) return false;

    var parts:Array<String> = field.split('.');
    var current:Dynamic = cls;
    for (i in 0...(parts.length - 1))
    {
      current = getSegment(current, parts[i], false);
      if (current == null) return false;
    }
    Reflect.setProperty(current, parts[parts.length - 1], value);
    return true;
  }

  static function classNamed(name:String):Null<Class<Dynamic>>
  {
    var cls:Null<Class<Dynamic>> = Type.resolveClass(name);
    // `FlxG`, `FlxMath`... are usually written without their package.
    if (cls == null) cls = Type.resolveClass('flixel.' + name);
    if (cls == null) cls = Type.resolveClass('flixel.math.' + name);
    if (cls == null) cls = Type.resolveClass('flixel.util.' + name);
    if (cls == null) cls = Type.resolveClass('flixel.tweens.' + name);
    if (cls == null) cls = Type.resolveClass('funkin.play.' + name);
    return cls;
  }

  static function rootFor(name:String):Dynamic
  {
    var open:Int = name.indexOf('[');
    return resolve(open >= 0 ? name.substr(0, open) : name);
  }

  static function alias(name:String):String
  {
    return PROPERTY_ALIASES.exists(name) ? PROPERTY_ALIASES.get(name) : name;
  }

  /**
   * One step of a property path: `x`, or `members[2]`.
   */
  static function getSegment(object:Dynamic, segment:String, isRoot:Bool):Dynamic
  {
    var open:Int = segment.indexOf('[');
    if (open < 0) return Reflect.getProperty(object, isRoot ? alias(segment) : segment);

    var holder:Dynamic = Reflect.getProperty(object, segment.substr(0, open));
    if (holder == null) return null;
    var index:Null<Int> = Std.parseInt(segment.substring(open + 1, segment.indexOf(']')));
    return index == null ? null : holder[index];
  }

  // ---------------------------------------------------------------------------------------------------------------
  // Groups (strums)
  // ---------------------------------------------------------------------------------------------------------------

  /**
   * The strums of a Psych group: `strumLineNotes` (the opponent's, then the player's), `opponentStrums` or `playerStrums`.
   */
  public static function strumGroup(name:String):Null<Array<FlxSprite>>
  {
    var game:Null<PlayState> = PlayState.instance;
    if (game == null) return null;

    var opponent:Array<FlxSprite> = [for (strum in (game.opponentStrumline?.strumlineNotes?.members ?? [])) cast strum];
    var player:Array<FlxSprite> = [for (strum in (game.playerStrumline?.strumlineNotes?.members ?? [])) cast strum];

    switch (name)
    {
      case 'strumLineNotes':
        return opponent.concat(player);
      case 'opponentStrums':
        return opponent;
      case 'playerStrums':
        return player;
      default:
        return null;
    }
  }

  /**
   * An item of a group, by index: one of the strums, or a member of any other group.
   */
  public static function groupItem(group:String, index:Int):Dynamic
  {
    var strums:Null<Array<FlxSprite>> = strumGroup(group);
    if (strums != null) return strums[index];

    var holder:Dynamic = getProperty(group);
    if (holder == null) return null;

    var members:Dynamic = Reflect.getProperty(holder, 'members') ?? holder;
    return Std.isOfType(members, Array) ? (cast members : Array<Dynamic>)[index] : null;
  }

  /**
   * Read a property of an item of a group (`getPropertyFromGroup('strumLineNotes', 4, 'x')`).
   */
  public static function getFromItem(item:Dynamic, field:String):Dynamic
  {
    var current:Dynamic = item;
    for (part in field.split('.'))
    {
      if (current == null) return null;
      current = getSegment(current, part, false);
    }
    return current;
  }

  public static function setOnItem(item:Dynamic, field:String, value:Dynamic):Bool
  {
    if (item == null) return false;

    var parts:Array<String> = field.split('.');
    var current:Dynamic = item;
    for (i in 0...(parts.length - 1))
    {
      current = getSegment(current, parts[i], false);
      if (current == null) return false;
    }
    Reflect.setProperty(current, parts[parts.length - 1], value);
    return true;
  }

  // ---------------------------------------------------------------------------------------------------------------
  // Cameras, colors, easing
  // ---------------------------------------------------------------------------------------------------------------

  /**
   * The camera a script means by a name (`camHUD`, `hud`, `camOther`...). Anything else is the game camera.
   */
  public static function camera(name:String):FlxCamera
  {
    var game:Null<PlayState> = PlayState.instance;
    switch ((name ?? '').toLowerCase())
    {
      case 'camhud' | 'hud':
        return game?.camHUD ?? FlxG.camera;
      case 'camother' | 'other':
        return game?.camCutscene ?? FlxG.camera;
      default:
        return game?.camGame ?? FlxG.camera;
    }
  }

  /**
   * Psych's `FlxColor` strings: `FF0000`, `0xFFFF0000`, `#FF0000` or a color name.
   */
  public static function color(value:String):FlxColor
  {
    if (value == null) return FlxColor.WHITE;
    var text:String = StringTools.trim(value);
    if (!StringTools.startsWith(text, '#') && !StringTools.startsWith(text, '0x') && ~/^[0-9a-fA-F]{6,8}$/.match(text)) text = '#' + text;
    var parsed:Null<FlxColor> = FlxColor.fromString(text);
    return parsed ?? FlxColor.WHITE;
  }

  public static function ease(name:String):EaseFunction
  {
    var found:Dynamic = Reflect.field(FlxEase, name ?? 'linear');
    return Reflect.isFunction(found) ? found : FlxEase.linear;
  }
}
#end
