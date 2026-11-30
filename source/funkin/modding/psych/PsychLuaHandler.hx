package funkin.modding.psych;

#if FEATURE_PSYCH_LUA
import funkin.data.song.importer.FnfEngineLibrary;
import funkin.modding.events.ScriptEvent;
import funkin.play.PlayState;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

/**
 * Runs the Lua scripts of converted Psych Engine mods while a song is playing.
 *
 * `FnfEngineLibrary` copies the scripts of a Psych mod (`scripts/*.lua` and `data/<song>/*.lua`) next to the converted song,
 * in `psych-scripts/<song id>/`. When the song is created `PlayState` calls `onSongCreate`, and from then on every script event
 * (`PlayState.dispatchEvent`) goes through `onScriptEvent`, which calls the Psych callback that matches it.
 *
 * Nothing in here is allowed to throw: a broken script is reported in the log and the game goes on.
 */
class PsychLuaHandler
{
  public static final scripts:Array<PsychLuaScript> = [];

  /**
   * The folder of the scripts of the song that is playing.
   */
  static var scriptsDir:String = '';

  static var slug:String = '';
  static var createPostCalled:Bool = false;

  /**
   * Load the scripts of the song that was just created (and forget those of the previous run).
   */
  public static function onSongCreate(game:PlayState):Void
  {
    try
    {
      destroy();

      var songId:Null<String> = game.currentSong?.id;
      if (songId == null || FnfEngineLibrary.generatedModDir == '') return;

      scriptsDir = Path.join([FnfEngineLibrary.generatedModDir, 'psych-scripts', songId]);
      if (!FileSystem.exists(scriptsDir) || !FileSystem.isDirectory(scriptsDir)) return;

      var slugPath:String = Path.join([scriptsDir, '_mod.txt']);
      slug = FileSystem.exists(slugPath) ? StringTools.trim(File.getContent(slugPath)) : '';

      var files:Array<String> = FileSystem.readDirectory(scriptsDir).filter(f -> StringTools.endsWith(f.toLowerCase(), '.lua'));
      files.sort((a, b) -> a < b ? -1 : (a > b ? 1 : 0));
      for (file in files)
        addScript(Path.join([scriptsDir, file]), slug, false);

      call('onCreate', []);
    }
    catch (e:Dynamic)
    {
      trace('[PsychLua] Could not load the scripts: $e');
    }
  }

  /**
   * Start a script. Used by the song loader and by `addLuaScript`.
   */
  public static function addScript(path:String, modSlug:String, ignoreAlreadyRunning:Bool):Void
  {
    var file:String = StringTools.endsWith(path, '.lua') ? path : path + '.lua';
    if (!FileSystem.exists(file)) file = Path.join([scriptsDir, Path.withoutDirectory(file)]);
    if (!FileSystem.exists(file))
    {
      trace('[PsychLua] Script not found: $path');
      return;
    }

    if (!ignoreAlreadyRunning)
    {
      for (script in scripts)
      {
        if (script.scriptName == file && !script.closed) return;
      }
    }
    scripts.push(new PsychLuaScript(file, modSlug));
  }

  /**
   * Stop all the scripts and remove what they made.
   */
  public static function destroy():Void
  {
    for (script in scripts)
      script.close();
    scripts.resize(0);
    PsychLuaUtils.reset();
    createPostCalled = false;
  }

  /**
   * Call a function in every script that has it.
   * @return `Function_Stop` (or `Function_StopAll`) if a script asked for it, so the caller can cancel what it was about to do.
   */
  public static function call(func:String, args:Array<Dynamic>):Dynamic
  {
    var result:Dynamic = PsychLuaUtils.Function_Continue;

    for (script in scripts.copy())
    {
      if (script.closed) continue;

      var returned:Dynamic = script.call(func, args);
      if (returned == PsychLuaUtils.Function_StopLua) script.close();
      else if (returned == PsychLuaUtils.Function_Stop || returned == PsychLuaUtils.Function_StopAll) result = returned;
    }
    return result;
  }

  static function setAll(name:String, value:Dynamic):Void
  {
    for (script in scripts)
      script.set(name, value);
  }

  /**
   * Called with every event `PlayState` dispatches; calls the Psych callback that matches it.
   */
  public static function onScriptEvent(event:ScriptEvent):Void
  {
    if (scripts.length == 0 && event.type != DESTROY) return;

    try
    {
      switch (event.type)
      {
        case UPDATE:
          if (!createPostCalled)
          {
            createPostCalled = true;
            call('onCreatePost', []);
          }
          var elapsed:Float = cast(event, UpdateScriptEvent).elapsed;
          call('onUpdate', [elapsed]);
          call('onUpdatePost', [elapsed]);

        case SONG_BEAT_HIT:
          var beat:SongTimeScriptEvent = cast event;
          setAll('curBeat', beat.beat);
          setAll('curSection', Std.int(beat.beat / 4));
          call('onBeatHit', []);
          if (beat.beat % 4 == 0) call('onSectionHit', []);

        case SONG_STEP_HIT:
          var step:SongTimeScriptEvent = cast event;
          setAll('curStep', step.step);
          call('onStepHit', []);

        case NOTE_HIT:
          var hit:NoteScriptEvent = cast event;
          var isPlayer:Bool = hit.note.noteData.getStrumlineIndex() == 0;
          var hitArgs:Array<Dynamic> = [0, hit.note.noteData.getDirection(), hit.note.kind ?? '', hit.note.noteData.length > 0];
          call(isPlayer ? 'goodNoteHitPre' : 'opponentNoteHitPre', hitArgs);
          call(isPlayer ? 'goodNoteHit' : 'opponentNoteHit', [0, hit.note.noteData.getDirection(), hit.note.kind ?? '', hit.note.noteData.length > 0]);

        case NOTE_MISS:
          var miss:NoteScriptEvent = cast event;
          call('noteMiss', [0, miss.note.noteData.getDirection(), miss.note.kind ?? '', miss.note.noteData.length > 0]);

        case NOTE_GHOST_MISS:
          call('noteMissPress', [cast(event, GhostMissNoteScriptEvent).dir]);

        case SONG_EVENT:
          var songEvent:SongEventScriptEvent = cast event;
          var values:Array<String> = [];
          if (songEvent.eventData.value != null)
          {
            for (field in Reflect.fields(songEvent.eventData.value))
              values.push(Std.string(Reflect.field(songEvent.eventData.value, field)));
          }
          call('onEvent', [songEvent.eventData.eventKind, values[0] ?? '', values[1] ?? '', songEvent.eventData.time]);

        case COUNTDOWN_START:
          if (call('onStartCountdown', []) == PsychLuaUtils.Function_Stop && event.cancelable) event.cancelEvent();

        case COUNTDOWN_STEP:
          // Psych counts the ticks 0 to 3 (three, two, one, go).
          var tick:Int = switch (cast(event, CountdownScriptEvent).step)
          {
            case THREE: 0;
            case TWO: 1;
            case ONE: 2;
            case GO: 3;
            default: -1;
          };
          if (tick >= 0) call('onCountdownTick', [tick]);

        case COUNTDOWN_END:
          setAll('startedCountdown', true);
          call('onCountdownStarted', []);

        case SONG_START:
          call('onSongStart', []);

        case SONG_END:
          call('onEndSong', []);

        case GAME_OVER:
          setAll('inGameOver', true);
          call('onGameOver', []);
          call('onGameOverStart', []);

        case PAUSE:
          call('onPause', []);

        case RESUME:
          call('onResume', []);

        case DESTROY:
          call('onDestroy', []);
          destroy();

        default:
      }
    }
    catch (e:Dynamic)
    {
      trace('[PsychLua] Error handling ${event.type}: $e');
    }
  }
}
#end
