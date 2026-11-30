package funkin.modding.psych;

#if FEATURE_PSYCH_LUA
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.text.FlxText;
import flixel.util.FlxAxes;
import flixel.tweens.FlxTween;
import flixel.util.FlxTimer;
import funkin.Conductor;
import funkin.Paths;
import funkin.audio.FunkinSound;
import funkin.graphics.FunkinSprite;
import funkin.play.PlayState;
import funkin.modding.psych.PsychLuaUtils.Function_Continue;
import funkin.modding.psych.PsychLuaUtils.Function_Stop;
import funkin.modding.psych.PsychLuaUtils.Function_StopAll;
import funkin.modding.psych.PsychLuaUtils.Function_StopHScript;
import funkin.modding.psych.PsychLuaUtils.Function_StopLua;
import funkin.modding.psych.PsychLuaUtils.objects;
import funkin.modding.psych.PsychLuaUtils.timers;
import funkin.modding.psych.PsychLuaUtils.tweens;
import funkin.modding.psych.PsychLuaUtils.variables;
import llua.*;
import openfl.utils.Assets;

/**
 * One Psych Engine `.lua` script, running in its own Lua state, with the core of Psych's Lua API available to it:
 * properties, sprites and texts, tweens and timers, sounds, cameras, health and score.
 *
 * Callbacks are called by `PsychLuaHandler` (`onCreate`, `onUpdate`, `onBeatHit`, `goodNoteHit`...).
 * Everything is implemented on top of V-Slice's `PlayState`, so a few Psych-only things (custom note types, events
 * and the HScript bridge) are not there.
 */
class PsychLuaScript
{
  public var lua:Null<State> = null;
  public var scriptName:String;
  public var closed:Bool = false;

  /**
   * The id of the Psych mod the script is part of. The mod's images and sounds are in a folder with this name.
   */
  public var slug:String;

  public function new(path:String, slug:String)
  {
    this.scriptName = path;
    this.slug = slug;

    lua = LuaL.newstate();
    LuaL.openlibs(lua);

    setVariables();
    registerFunctions();

    var result:Dynamic = LuaL.dofile(lua, path);
    var message:Null<String> = Lua.tostring(lua, result);
    if (message != null && result != 0)
    {
      trace('[PsychLua] Error in $path: $message');
      close();
    }
  }

  public function close():Void
  {
    closed = true;
    if (lua != null)
    {
      Lua.close(lua);
      lua = null;
    }
  }

  /**
   * Call a function of the script, if it has one.
   * @return What the function returned, or `Function_Continue`.
   */
  public function call(func:String, args:Array<Dynamic>):Dynamic
  {
    if (closed || lua == null) return Function_Continue;

    try
    {
      Lua.getglobal(lua, func);
      var type:Int = Lua.type(lua, -1);
      if (type != Lua.LUA_TFUNCTION)
      {
        Lua.pop(lua, 1);
        return Function_Continue;
      }

      for (arg in args)
        Convert.toLua(lua, arg);

      var status:Int = Lua.pcall(lua, args.length, 1, 0);
      if (status != Lua.LUA_OK)
      {
        trace('[PsychLua] Error in $scriptName ($func): ${Lua.tostring(lua, -1)}');
        Lua.pop(lua, 1);
        return Function_Continue;
      }

      var result:Dynamic = cast Convert.fromLua(lua, -1);
      Lua.pop(lua, 1);
      return result ?? Function_Continue;
    }
    catch (e:Dynamic)
    {
      trace('[PsychLua] $e');
    }
    return Function_Continue;
  }

  /**
   * Set a global variable of the script.
   */
  public function set(name:String, value:Dynamic):Void
  {
    if (lua == null) return;
    Convert.toLua(lua, value);
    Lua.setglobal(lua, name);
  }

  function setVariables():Void
  {
    set('Function_Stop', Function_Stop);
    set('Function_Continue', Function_Continue);
    set('Function_StopLua', Function_StopLua);
    set('Function_StopHScript', Function_StopHScript);
    set('Function_StopAll', Function_StopAll);
    set('luaDebugMode', false);
    set('luaDeprecatedWarnings', true);
    set('version', '1.0.4');
    set('modFolder', slug);

    set('screenWidth', FlxG.width);
    set('screenHeight', FlxG.height);
    set('downscroll', funkin.Preferences.downscroll);
    set('middlescroll', false);
    set('startedCountdown', false);

    var game:Null<PlayState> = PlayState.instance;
    if (game == null) return;

    set('curBpm', Conductor.instance.bpm);
    set('bpm', Conductor.instance.bpm);
    set('crochet', Conductor.instance.beatLengthMs);
    set('stepCrochet', Conductor.instance.stepLengthMs);
    set('songLength', FlxG.sound.music?.length ?? 0);
    set('songName', game.currentSong?.songName ?? '');
    set('songPath', game.currentSong?.id ?? '');
    set('curStage', game.currentStageId);
    set('difficultyName', game.currentDifficulty);
    set('isStoryMode', funkin.play.PlayStatePlaylist.isStoryMode);
    set('curBeat', 0);
    set('curStep', 0);
    set('curSection', 0);
    set('scrollSpeed', game.currentChart?.scrollSpeed ?? 1.0);
    set('hasVocals', game.vocals != null);
  }

  // ---------------------------------------------------------------------------------------------------------------
  // The API
  // ---------------------------------------------------------------------------------------------------------------

  inline static function game():Null<PlayState>
  {
    return PlayState.instance;
  }

  function add(name:String, func:Dynamic):Void
  {
    Lua_helper.add_callback(lua, name, func);
  }

  /**
   * An image of the mod (`images/<mod>/<image>`) if it has one, or the base game's.
   */
  function imageKey(image:String):String
  {
    var own:String = slug + '/' + image;
    return (slug != '' && Assets.exists(Paths.image(own))) ? own : image;
  }

  function soundKey(sound:String):String
  {
    var own:String = slug + '/' + sound;
    return (slug != '' && Assets.exists(Paths.sound(own))) ? own : sound;
  }

  function registerFunctions():Void
  {
    // --- Basics ---------------------------------------------------------------------------------------------------
    add('debugPrint', function(text1:Dynamic = '', text2:Dynamic = '', text3:Dynamic = '', text4:Dynamic = '', text5:Dynamic = '')
    {
      trace('[PsychLua] ' + [text1, text2, text3, text4, text5].join(' '));
    });
    add('close', function()
    {
      closed = true;
      return closed;
    });
    add('getRandomInt', function(min:Int, max:Int = 2147483647, exclude:String = '')
    {
      var excluded:Array<Int> = [for (value in exclude.split(',')) if (Std.parseInt(StringTools.trim(value)) != null) Std.parseInt(StringTools.trim(value))];
      return FlxG.random.int(min, max, excluded);
    });
    add('getRandomFloat', function(min:Float, max:Float = 1, exclude:String = '')
    {
      var excluded:Array<Float> = [for (value in exclude.split(',')) if (!Math.isNaN(Std.parseFloat(value))) Std.parseFloat(value)];
      return FlxG.random.float(min, max, excluded);
    });
    add('getRandomBool', function(chance:Float = 50)
    {
      return FlxG.random.bool(chance);
    });
    add('getColorFromHex', function(hex:String)
    {
      return PsychLuaUtils.color(hex) & 0xFFFFFF;
    });
    add('getSongPosition', function()
    {
      return Conductor.instance.songPosition;
    });
    add('stringStartsWith', function(str:String, start:String) return StringTools.startsWith(str, start));
    add('stringEndsWith', function(str:String, end:String) return StringTools.endsWith(str, end));
    add('stringSplit', function(str:String, split:String) return str.split(split));
    add('stringTrim', function(str:String) return StringTools.trim(str));

    // --- Variables shared between scripts -------------------------------------------------------------------------
    add('setVar', function(name:String, value:Dynamic)
    {
      variables.set(name, value);
      return value;
    });
    add('getVar', function(name:String) return variables.get(name));

    // --- Properties -----------------------------------------------------------------------------------------------
    add('getProperty', function(variable:String) return PsychLuaUtils.getProperty(variable));
    add('setProperty', function(variable:String, value:Dynamic) return PsychLuaUtils.setProperty(variable, value));
    add('getPropertyFromClass', function(className:String, variable:String) return PsychLuaUtils.getFromClass(className, variable));
    add('setPropertyFromClass', function(className:String, variable:String, value:Dynamic) return PsychLuaUtils.setOnClass(className, variable, value));

    // --- Sprites --------------------------------------------------------------------------------------------------
    add('makeLuaSprite', function(tag:String, ?image:String, ?x:Float = 0, ?y:Float = 0)
    {
      removeObject(tag, true);
      var sprite:FunkinSprite = new FunkinSprite(x, y);
      if (image != null && image != '') sprite.loadGraphic(Paths.image(imageKey(image)));
      sprite.scrollFactor.set(1, 1);
      objects.set(tag, sprite);
    });
    add('makeAnimatedLuaSprite', function(tag:String, ?image:String, ?x:Float = 0, ?y:Float = 0)
    {
      removeObject(tag, true);
      var sprite:FunkinSprite = new FunkinSprite(x, y);
      if (image != null && image != '') sprite.frames = Paths.getSparrowAtlas(imageKey(image));
      sprite.scrollFactor.set(1, 1);
      objects.set(tag, sprite);
    });
    add('makeGraphic', function(obj:String, width:Int = 256, height:Int = 256, color:String = 'FFFFFF')
    {
      var sprite:Null<FlxSprite> = objects.get(obj);
      if (sprite != null) sprite.makeGraphic(width, height, PsychLuaUtils.color(color));
    });
    add('addLuaSprite', function(tag:String, ?inFront:Bool = false)
    {
      var sprite:Null<FlxSprite> = objects.get(tag);
      var stage = game()?.currentStage;
      if (sprite == null || stage == null || stage.members.contains(sprite)) return;

      // Sprites of a script go behind the characters, or in front of everything on the stage.
      sprite.zIndex = inFront ? 10000 : 50;
      stage.add(sprite);
      stage.refresh();
    });
    add('removeLuaSprite', function(tag:String, ?destroy:Bool = true)
    {
      removeObject(tag, destroy);
    });
    add('luaSpriteExists', function(tag:String) return objects.exists(tag) && Std.isOfType(objects.get(tag), FunkinSprite));
    add('addAnimationByPrefix', function(obj:String, name:String, prefix:String, framerate:Float = 24, loop:Bool = true)
    {
      var sprite:Null<FlxSprite> = objectFor(obj);
      if (sprite == null) return false;
      sprite.animation.addByPrefix(name, prefix, framerate, loop);
      if (sprite.animation.curAnim == null) sprite.animation.play(name, true);
      return true;
    });
    add('addAnimationByIndices', function(obj:String, name:String, prefix:String, indices:Dynamic, framerate:Float = 24, loop:Bool = false)
    {
      var sprite:Null<FlxSprite> = objectFor(obj);
      if (sprite == null) return false;

      var frames:Array<Int> = [];
      if (Std.isOfType(indices, String))
      {
        for (value in (cast indices : String).split(','))
        {
          var index:Null<Int> = Std.parseInt(StringTools.trim(value));
          if (index != null) frames.push(index);
        }
      }
      else if (Std.isOfType(indices, Array))
      {
        for (value in (cast indices : Array<Dynamic>))
          frames.push(Std.int(value));
      }
      sprite.animation.addByIndices(name, prefix, frames, '', framerate, loop);
      if (sprite.animation.curAnim == null) sprite.animation.play(name, true);
      return true;
    });
    add('objectPlayAnimation', function(obj:String, name:String, forced:Bool = false, startFrame:Int = 0)
    {
      var sprite:Null<Dynamic> = objectFor(obj) ?? PsychLuaUtils.resolve(obj);
      if (sprite == null) return false;
      if (Std.isOfType(sprite, funkin.play.character.BaseCharacter))
      {
        (cast sprite : funkin.play.character.BaseCharacter).playAnimation(name, forced);
        return true;
      }
      (cast sprite : FlxSprite).animation.play(name, forced, false, startFrame);
      return true;
    });
    add('scaleObject', function(obj:String, x:Float, y:Float, updateHitbox:Bool = true)
    {
      var sprite:Null<FlxSprite> = objectFor(obj);
      if (sprite == null) return;
      sprite.scale.set(x, y);
      if (updateHitbox) sprite.updateHitbox();
    });
    add('setGraphicSize', function(obj:String, x:Float, y:Float = 0, updateHitbox:Bool = true)
    {
      var sprite:Null<FlxSprite> = objectFor(obj);
      if (sprite == null) return;
      sprite.setGraphicSize(x, y);
      if (updateHitbox) sprite.updateHitbox();
    });
    add('updateHitbox', function(obj:String)
    {
      objectFor(obj)?.updateHitbox();
    });
    add('setScrollFactor', function(obj:String, x:Float = 1, y:Float = 1)
    {
      objectFor(obj)?.scrollFactor.set(x, y);
    });
    add('screenCenter', function(obj:String, pos:String = 'xy')
    {
      var sprite:Null<FlxSprite> = objectFor(obj);
      if (sprite == null) return;
      switch (pos.toLowerCase())
      {
        case 'x':
          sprite.screenCenter(FlxAxes.X);
        case 'y':
          sprite.screenCenter(FlxAxes.Y);
        default:
          sprite.screenCenter();
      }
    });
    add('setObjectCamera', function(obj:String, camera:String = '')
    {
      var sprite:Null<FlxSprite> = objectFor(obj);
      if (sprite == null) return false;
      sprite.cameras = [PsychLuaUtils.camera(camera)];
      return true;
    });
    add('characterPlayAnim', function(character:String, anim:String, forced:Bool = false)
    {
      var target:Dynamic = PsychLuaUtils.resolve(character);
      if (target == null || !Std.isOfType(target, funkin.play.character.BaseCharacter)) return;
      (cast target : funkin.play.character.BaseCharacter).playAnimation(anim, forced);
    });

    // --- Texts ----------------------------------------------------------------------------------------------------
    add('makeLuaText', function(tag:String, text:String, width:Int = 0, x:Float = 0, y:Float = 0)
    {
      removeObject(tag, true);
      var label:FlxText = new FlxText(x, y, width, text, 16);
      label.scrollFactor.set(0, 0);
      label.cameras = [PsychLuaUtils.camera('camHUD')];
      objects.set(tag, label);
    });
    add('setTextString', function(tag:String, text:String)
    {
      var label:Null<FlxText> = textFor(tag);
      if (label != null) label.text = text;
    });
    add('setTextSize', function(tag:String, size:Int)
    {
      var label:Null<FlxText> = textFor(tag);
      if (label != null) label.size = size;
    });
    add('setTextColor', function(tag:String, color:String)
    {
      var label:Null<FlxText> = textFor(tag);
      if (label != null) label.color = PsychLuaUtils.color(color);
    });
    add('setTextAlignment', function(tag:String, alignment:String = 'left')
    {
      var label:Null<FlxText> = textFor(tag);
      if (label != null) label.alignment = switch (alignment.toLowerCase())
      {
        case 'right': FlxTextAlign.RIGHT;
        case 'center': FlxTextAlign.CENTER;
        default: FlxTextAlign.LEFT;
      };
    });
    add('getTextString', function(tag:String) return textFor(tag)?.text);
    add('addLuaText', function(tag:String)
    {
      var label:Null<FlxText> = textFor(tag);
      var state = game();
      if (label == null || state == null || state.members.contains(label)) return;
      label.zIndex = 5000;
      state.add(label);
      state.refresh();
    });
    add('removeLuaText', function(tag:String, destroy:Bool = true)
    {
      removeObject(tag, destroy);
    });

    // --- Tweens and timers ----------------------------------------------------------------------------------------
    add('doTweenX', function(tag:String, vars:String, value:Float, duration:Float, ease:String = 'linear') return tween(tag, vars, {x: value}, duration, ease));
    add('doTweenY', function(tag:String, vars:String, value:Float, duration:Float, ease:String = 'linear') return tween(tag, vars, {y: value}, duration, ease));
    add('doTweenAngle', function(tag:String, vars:String, value:Float, duration:Float, ease:String = 'linear') return tween(tag, vars, {angle: value}, duration, ease));
    add('doTweenAlpha', function(tag:String, vars:String, value:Float, duration:Float, ease:String = 'linear') return tween(tag, vars, {alpha: value}, duration, ease));
    add('doTweenZoom', function(tag:String, vars:String, value:Float, duration:Float, ease:String = 'linear') return tween(tag, vars, {zoom: value}, duration, ease));
    add('cancelTween', function(tag:String)
    {
      var running:Null<FlxTween> = tweens.get(tag);
      if (running != null) running.cancel();
      tweens.remove(tag);
    });
    add('runTimer', function(tag:String, time:Float = 1, loops:Int = 1)
    {
      var old:Null<FlxTimer> = timers.get(tag);
      if (old != null) old.cancel();
      timers.set(tag, new FlxTimer().start(time, function(timer:FlxTimer)
      {
        PsychLuaHandler.call('onTimerCompleted', [tag, timer.loops, timer.loopsLeft]);
        if (timer.loopsLeft == 0) timers.remove(tag);
      }, loops));
    });
    add('cancelTimer', function(tag:String)
    {
      var old:Null<FlxTimer> = timers.get(tag);
      if (old != null) old.cancel();
      timers.remove(tag);
    });

    // --- Sound ----------------------------------------------------------------------------------------------------
    add('playSound', function(sound:String, volume:Float = 1, ?tag:String = null)
    {
      FunkinSound.playOnce(Paths.sound(soundKey(sound)), volume);
    });
    add('precacheImage', function(name:String) {});
    add('precacheSound', function(name:String) {});

    // --- Cameras --------------------------------------------------------------------------------------------------
    add('cameraShake', function(camera:String, intensity:Float, duration:Float)
    {
      PsychLuaUtils.camera(camera).shake(intensity, duration);
    });
    add('cameraFlash', function(camera:String, color:String, duration:Float, forced:Bool = false)
    {
      PsychLuaUtils.camera(camera).flash(PsychLuaUtils.color(color), duration, null, forced);
    });
    add('cameraFade', function(camera:String, color:String, duration:Float, forced:Bool = false)
    {
      PsychLuaUtils.camera(camera).fade(PsychLuaUtils.color(color), duration, false, null, forced);
    });

    // --- Health, score and the song -------------------------------------------------------------------------------
    add('getHealth', function() return game()?.health ?? 1.0);
    add('setHealth', function(value:Float)
    {
      var state = game();
      if (state != null) state.health = value;
    });
    add('addHealth', function(value:Float)
    {
      var state = game();
      if (state != null) state.health += value;
    });
    add('getScore', function() return game()?.songScore ?? 0);
    add('setScore', function(value:Int)
    {
      var state = game();
      if (state != null) state.songScore = value;
    });
    add('addScore', function(value:Int = 0)
    {
      var state = game();
      if (state != null) state.songScore += value;
    });
    add('startCountdown', function()
    {
      game()?.startCountdown();
      return true;
    });
    add('endSong', function()
    {
      game()?.endSong(false);
      return true;
    });

    // --- Input ----------------------------------------------------------------------------------------------------
    add('keyboardJustPressed', function(name:String) return Reflect.getProperty(FlxG.keys.justPressed, name.toUpperCase()) == true);
    add('keyboardPressed', function(name:String) return Reflect.getProperty(FlxG.keys.pressed, name.toUpperCase()) == true);
    add('keyboardJustReleased', function(name:String) return Reflect.getProperty(FlxG.keys.justReleased, name.toUpperCase()) == true);
    add('getMouseX', function(camera:String = 'game') return FlxG.mouse.getScreenPosition(PsychLuaUtils.camera(camera)).x);
    add('getMouseY', function(camera:String = 'game') return FlxG.mouse.getScreenPosition(PsychLuaUtils.camera(camera)).y);

    // --- Other scripts --------------------------------------------------------------------------------------------
    add('addLuaScript', function(path:String, ignoreAlreadyRunning:Bool = false)
    {
      PsychLuaHandler.addScript(path, slug, ignoreAlreadyRunning);
    });
    add('callOnLuas', function(func:String, ?args:Array<Dynamic>)
    {
      PsychLuaHandler.call(func, args ?? []);
    });
  }

  // ---------------------------------------------------------------------------------------------------------------
  // Internals
  // ---------------------------------------------------------------------------------------------------------------

  /**
   * An object of a script, or a sprite of the stage found by name (`boyfriend`...).
   */
  function objectFor(name:String):Null<FlxSprite>
  {
    if (objects.exists(name)) return objects.get(name);
    var found:Dynamic = PsychLuaUtils.resolve(name);
    return Std.isOfType(found, FlxSprite) ? cast found : null;
  }

  function textFor(tag:String):Null<FlxText>
  {
    var found:Null<FlxSprite> = objects.get(tag);
    return Std.isOfType(found, FlxText) ? cast found : null;
  }

  function removeObject(tag:String, destroy:Bool):Void
  {
    var sprite:Null<FlxSprite> = objects.get(tag);
    if (sprite == null) return;

    sprite.kill();
    game()?.currentStage?.remove(sprite, true);
    game()?.remove(sprite, true);
    if (destroy) sprite.destroy();
    objects.remove(tag);
  }

  function tween(tag:String, vars:String, values:Dynamic, duration:Float, ease:String):Dynamic
  {
    var target:Dynamic = objectFor(vars) ?? PsychLuaUtils.resolve(vars);
    if (target == null)
    {
      trace('[PsychLua] Tween "$tag": "$vars" doesn\'t exist.');
      return null;
    }

    var old:Null<FlxTween> = tweens.get(tag);
    if (old != null) old.cancel();

    tweens.set(tag, FlxTween.tween(target, values, duration, {
      ease: PsychLuaUtils.ease(ease),
      onComplete: function(_)
      {
        tweens.remove(tag);
        PsychLuaHandler.call('onTweenCompleted', [tag, vars]);
      }
    }));
    return tag;
  }
}
#end
