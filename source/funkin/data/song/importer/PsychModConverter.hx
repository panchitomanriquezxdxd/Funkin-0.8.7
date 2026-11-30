package funkin.data.song.importer;

#if sys
import haxe.Json;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

/**
 * Converts the content of a whole Psych Engine mod (0.7.3 and 1.0.4, older versions mostly work too) so V-Slice can use it.
 * The songs themselves are converted by `FnfEngineImporter`; this class takes care of everything around them:
 *
 * - `characters/<id>.json` and their images -> V-Slice characters (`data/characters`), with their health icons.
 * - `stages/<id>.json` -> V-Slice stages (character positions, camera and zoom, over a plain background).
 * - `weeks/<id>.json` -> V-Slice levels, so the songs keep the week they belong to (and its title image).
 *
 * Everything that is generated is namespaced with the mod's name (`<mod>-<character>`, `images/<mod>/...`), so a mod can never
 * replace a character, an icon or an image of the base game or of another mod.
 *
 * Not converted: Lua / HScript scripts, custom note types and events, shaders, videos and the stage props that a script builds
 * (V-Slice can't run Psych's scripting API). Songs that need them play without those effects.
 *
 * Nothing here ever throws: when something can't be converted it is left out, and the song falls back to the base game's content.
 */
class PsychModConverter
{
  /**
   * The folders of a Psych mod that are never songs.
   */
  static final NON_SONG_FOLDERS:Array<String> = [
    'characters', 'weeks', 'stages', 'images', 'sounds', 'music', 'videos', 'scripts', 'shaders', 'fonts', 'custom_events', 'custom_notetypes', 'achievements',
    'portraits', 'mobile'
  ];

  // The versions of the V-Slice data formats written here (the same as `CHARACTER_DATA_VERSION`, `STAGE_DATA_VERSION` and `LEVEL_DATA_VERSION`).
  static final CHARACTER_VERSION:String = '1.0.2';
  static final STAGE_VERSION:String = '1.0.2';
  static final LEVEL_VERSION:String = '1.0.2';

  /**
   * Size of a character's frame when it can't be read from its atlas.
   */
  static final DEFAULT_FRAME_WIDTH:Float = 350;
  static final DEFAULT_FRAME_HEIGHT:Float = 400;

  /**
   * The folder of the Psych mod.
   */
  public final root:String;

  /**
   * Short id of the mod, used as a prefix for everything generated.
   */
  public final slug:String;

  /**
   * Name of the mod, from its `pack.json` or its folder.
   */
  public final name:String;

  final modDir:String;
  final characterCache:Map<String, String> = [];
  final stageCache:Map<String, String> = [];
  final iconCache:Map<String, String> = [];

  /**
   * @param root The folder of the Psych mod.
   * @param slug The prefix for the generated content.
   * @param modDir The generated V-Slice mod the content is written to.
   */
  public function new(root:String, slug:String, modDir:String)
  {
    this.root = root;
    this.slug = slug;
    this.modDir = modDir;

    var packName:Null<String> = null;
    var pack:Null<Dynamic> = readJson(Path.join([root, 'pack.json']));
    if (pack != null) packName = str(Reflect.field(pack, 'name'));
    this.name = (packName != null && packName != '') ? packName : Path.withoutDirectory(root);
  }

  /**
   * Whether a folder is the root of a Psych mod: it has a `pack.json`, or the content folders of a mod.
   */
  public static function isModRoot(dir:String):Bool
  {
    if (FileSystem.exists(Path.join([dir, 'pack.json']))) return true;
    for (folder in ['characters', 'weeks', 'stages'])
    {
      var path:String = Path.join([dir, folder]);
      if (FileSystem.exists(path) && FileSystem.isDirectory(path)) return true;
    }
    return false;
  }

  /**
   * Whether a folder is a content folder of a Psych mod (images, scripts...), which can't have songs in it.
   */
  public static function isContentFolder(path:String, mods:Array<PsychModConverter>):Bool
  {
    var name:String = Path.withoutDirectory(path).toLowerCase();
    if (NON_SONG_FOLDERS.indexOf(name) < 0) return false;
    var parent:String = Path.removeTrailingSlashes(Path.directory(path));
    for (mod in mods)
    {
      if (Path.removeTrailingSlashes(mod.root) == parent) return true;
    }
    return false;
  }

  /**
   * The converter of the mod that a path is inside of, if any.
   */
  public static function modFor(path:String, mods:Array<PsychModConverter>):Null<PsychModConverter>
  {
    for (mod in mods)
    {
      var prefix:String = Path.removeTrailingSlashes(mod.root) + '/';
      if (StringTools.startsWith(path, prefix)) return mod;
    }
    return null;
  }

  // ---------------------------------------------------------------------------------------------------------------
  // Characters
  // ---------------------------------------------------------------------------------------------------------------

  /**
   * The V-Slice id of a Psych character, converting it the first time it's asked for.
   * @param psychId The character's id in the Psych chart (`characters/<id>.json`).
   * @param asPlayer Psych mirrors a character when it's the player, and V-Slice has no such thing, so the player gets its own version.
   * @return The id to use in the song's metadata. A character that the mod doesn't define is left as it is (it is the base game's).
   */
  public function characterId(psychId:String, asPlayer:Bool):String
  {
    if (psychId == null || psychId == '') return psychId;

    var key:String = psychId + (asPlayer ? '|player' : '');
    if (characterCache.exists(key)) return characterCache.get(key);

    var result:String = psychId;
    try
    {
      var converted:Null<String> = convertCharacter(psychId, asPlayer);
      if (converted != null) result = converted;
    }
    catch (e:Dynamic)
    {
      trace('[PsychModConverter] Could not convert the character "$psychId" of "$name": $e');
    }
    characterCache.set(key, result);
    return result;
  }

  function convertCharacter(psychId:String, asPlayer:Bool):Null<String>
  {
    var json:Null<Dynamic> = readJson(Path.join([root, 'characters', psychId + '.json']));
    if (json == null) return null;

    // Psych's default is `characters/BOYFRIEND`.
    var image:String = str(Reflect.field(json, 'image')) ?? 'characters/BOYFRIEND';
    var assetPath:Null<String> = copyImage(image);
    if (assetPath == null)
    {
      trace('[PsychModConverter] The character "$psychId" of "$name" has no image ($image.png), so the base game one is used.');
      return null;
    }

    var scale:Float = num(Reflect.field(json, 'scale'), 1.0);
    if (scale == 0) scale = 1.0;
    var position:Array<Float> = pair(Reflect.field(json, 'position'));
    var cameraPosition:Array<Float> = pair(Reflect.field(json, 'camera_position'));
    var authoredFlip:Bool = Reflect.field(json, 'flip_x') == true;

    // The player is mirrored by Psych unless the character was already made for it (bf-like characters have `flip_x: true`).
    var flipX:Bool = asPlayer ? !authoredFlip : authoredFlip;
    var swapSides:Bool = asPlayer && !authoredFlip;

    // Where the character's corner is. Psych places the top-left corner at the stage position + `position`, while V-Slice places the feet
    // (bottom-center) at the stage position. So the size of the idle frame is needed to move one into the other.
    var psychAnimations:Array<Dynamic> = array(Reflect.field(json, 'animations'));
    var idlePrefix:String = '';
    for (anim in psychAnimations)
    {
      if (str(Reflect.field(anim, 'anim')) == 'idle' || (idlePrefix == '' && str(Reflect.field(anim, 'anim')) == 'danceLeft'))
      {
        idlePrefix = str(Reflect.field(anim, 'name')) ?? '';
      }
    }
    var size:{w:Float, h:Float} = idleFrameSize(Path.join([root, 'images', image + '.xml']), idlePrefix);
    var width:Float = size.w * scale;
    var height:Float = size.h * scale;

    var animations:Array<Dynamic> = [];
    var hasIdle:Bool = false;
    var hasDanceLeft:Bool = false;
    var hasDanceRight:Bool = false;
    for (anim in psychAnimations)
    {
      var animName:Null<String> = str(Reflect.field(anim, 'anim'));
      var prefix:Null<String> = str(Reflect.field(anim, 'name'));
      if (animName == null || prefix == null) continue;

      if (animName == 'idle') hasIdle = true;
      if (animName == 'danceLeft') hasDanceLeft = true;
      if (animName == 'danceRight') hasDanceRight = true;
      if (swapSides) animName = swapLeftRight(animName);

      // V-Slice draws an animation at `corner - offset * scale` and Psych at `corner - offset`; the position is folded into the offsets.
      var offsets:Array<Float> = pair(Reflect.field(anim, 'offsets'));
      var vsliceOffsets:Array<Float> = [
        round((offsets[0] - position[0] - width / 2) / scale),
        round((offsets[1] - position[1] - height) / scale)
      ];

      var indices:Array<Int> = [];
      for (index in array(Reflect.field(anim, 'indices')))
      {
        var value:Float = num(index, -1);
        if (value >= 0) indices.push(Std.int(value));
      }

      animations.push({
        name: animName,
        prefix: prefix,
        offsets: vsliceOffsets,
        looped: Reflect.field(anim, 'loop') == true,
        frameRate: Std.int(num(Reflect.field(anim, 'fps'), 24)),
        flipX: false,
        flipY: false,
        frameIndices: indices
      });
    }
    if (animations.length == 0) return null;

    // Psych's camera: the player's x goes the other way. `camera_position` is applied on top of the stage's own offsets.
    var cameraX:Float = position[0] + width / 2 + (asPlayer ? -cameraPosition[0] : cameraPosition[0]);
    var cameraY:Float = position[1] + height + cameraPosition[1];

    var iconId:String = convertIcon(str(Reflect.field(json, 'healthicon')) ?? psychId);

    var id:String = slug + '-' + FnfEngineLibrary.songIdFor(psychId) + (asPlayer ? '-player' : '');
    var data:Dynamic = {
      version: CHARACTER_VERSION,
      name: psychId,
      renderType: 'sparrow',
      assetPath: assetPath,
      scale: scale,
      healthIcon: {
        id: iconId,
        scale: 1.0,
        flipX: false,
        isPixel: false,
        offsets: [0, 0]
      },
      offsets: [0, 0],
      cameraOffsets: [round(cameraX), round(cameraY)],
      isPixel: Reflect.field(json, 'no_antialiasing') == true,
      danceEvery: (hasDanceLeft && hasDanceRight) ? 1.0 : 2.0,
      singTime: num(Reflect.field(json, 'sing_duration'), 4.0),
      animations: animations,
      startingAnimation: hasIdle ? 'idle' : (hasDanceLeft ? 'danceLeft' : animations[0].name),
      flipX: flipX
    };

    writeJson(Path.join([modDir, 'data', 'characters', id + '.json']), data);
    return id;
  }

  /**
   * The size of the first frame of an animation of a Sparrow atlas (`frameWidth` / `frameHeight` when the frame was trimmed).
   */
  function idleFrameSize(xmlPath:String, prefix:String):{w:Float, h:Float}
  {
    var size:{w:Float, h:Float} = {w: DEFAULT_FRAME_WIDTH, h: DEFAULT_FRAME_HEIGHT};
    if (!FileSystem.exists(xmlPath)) return size;

    try
    {
      var atlas:Null<Xml> = Xml.parse(File.getContent(xmlPath)).firstElement();
      if (atlas == null) return size;

      var firstFrame:Null<{w:Float, h:Float}> = null;
      for (sub in atlas.elements())
      {
        var subName:Null<String> = sub.get('name');
        if (subName == null) continue;

        var w:Float = num(sub.get('frameWidth') ?? sub.get('width'), 0);
        var h:Float = num(sub.get('frameHeight') ?? sub.get('height'), 0);
        if (w <= 0 || h <= 0) continue;

        if (firstFrame == null) firstFrame = {w: w, h: h};
        if (prefix != '' && StringTools.startsWith(subName, prefix))
        {
          return {w: w, h: h};
        }
      }
      if (firstFrame != null) return firstFrame;
    }
    catch (e:Dynamic)
    {
      trace('[PsychModConverter] Could not read the atlas $xmlPath: $e');
    }
    return size;
  }

  /**
   * `singLEFT` <-> `singRIGHT` (also `singLEFTmiss`, `singLEFT-alt`...).
   */
  static function swapLeftRight(animName:String):String
  {
    if (animName.indexOf('LEFT') >= 0) return StringTools.replace(animName, 'LEFT', 'RIGHT');
    if (animName.indexOf('RIGHT') >= 0) return StringTools.replace(animName, 'RIGHT', 'LEFT');
    return animName;
  }

  /**
   * Copy a health icon of the mod (`images/icons/icon-<name>.png`) next to the generated content.
   * @return The V-Slice health icon id. If the mod doesn't have the icon it's the same name, so the base game's icon is used.
   */
  function convertIcon(icon:String):String
  {
    if (iconCache.exists(icon)) return iconCache.get(icon);

    var result:String = icon;
    for (candidate in ['icons/icon-$icon', 'icons/$icon'])
    {
      var src:String = Path.join([root, 'images', candidate + '.png']);
      if (!FileSystem.exists(src)) continue;

      var id:String = slug + '-' + FnfEngineLibrary.songIdFor(icon);
      copyFile(src, Path.join([modDir, 'images', 'icons', 'icon-$id.png']));
      result = id;
      break;
    }
    iconCache.set(icon, result);
    return result;
  }

  // ---------------------------------------------------------------------------------------------------------------
  // Stages
  // ---------------------------------------------------------------------------------------------------------------

  /**
   * The V-Slice id of a Psych stage, converting it the first time it's asked for.
   * @return The same name if the mod doesn't define the stage (it's the base game's).
   */
  public function stageId(psychId:String):String
  {
    if (psychId == null || psychId == '') return psychId;
    if (stageCache.exists(psychId)) return stageCache.get(psychId);

    var result:String = psychId;
    try
    {
      var converted:Null<String> = convertStage(psychId);
      if (converted != null) result = converted;
    }
    catch (e:Dynamic)
    {
      trace('[PsychModConverter] Could not convert the stage "$psychId" of "$name": $e');
    }
    stageCache.set(psychId, result);
    return result;
  }

  function convertStage(psychId:String):Null<String>
  {
    var json:Null<Dynamic> = readJson(Path.join([root, 'stages', psychId + '.json']));
    if (json == null) return null;

    var bf:Array<Float> = pair(Reflect.field(json, 'boyfriend'), 770, 100);
    var gf:Array<Float> = pair(Reflect.field(json, 'girlfriend'), 400, 130);
    var dad:Array<Float> = pair(Reflect.field(json, 'opponent'), 100, 100);
    var bfCamera:Array<Float> = pair(Reflect.field(json, 'camera_boyfriend'));
    var dadCamera:Array<Float> = pair(Reflect.field(json, 'camera_opponent'));
    var gfCamera:Array<Float> = pair(Reflect.field(json, 'camera_girlfriend'));

    // The stage's props are built by a script in Psych, which can't run here: a plain background keeps the characters readable.
    var id:String = slug + '-' + FnfEngineLibrary.songIdFor(psychId);
    var data:Dynamic = {
      version: STAGE_VERSION,
      name: psychId,
      cameraZoom: num(Reflect.field(json, 'defaultZoom'), 0.9),
      directory: 'shared',
      props: [
        {
          name: 'background',
          assetPath: '#2B2B33',
          position: [-3000, -2000],
          zIndex: 0,
          scale: [8000, 5000]
        }
      ],
      characters: {
        bf: {
          zIndex: 300,
          position: bf,
          cameraOffsets: [-100 + bfCamera[0], -100 + bfCamera[1]]
        },
        dad: {
          zIndex: 200,
          position: dad,
          cameraOffsets: [150 + dadCamera[0], -100 + dadCamera[1]]
        },
        gf: {
          zIndex: 100,
          position: gf,
          cameraOffsets: [gfCamera[0], gfCamera[1]],
          alpha: Reflect.field(json, 'hide_girlfriend') == true ? 0.0 : 1.0
        }
      }
    };

    writeJson(Path.join([modDir, 'data', 'stages', id + '.json']), data);
    return id;
  }

  // ---------------------------------------------------------------------------------------------------------------
  // Weeks
  // ---------------------------------------------------------------------------------------------------------------

  /**
   * Turn the weeks of the mod (`weeks/*.json`) into V-Slice levels.
   * @param songIds The generated song ids of this mod, by the name Psych gives the song (see `FnfEngineLibrary.songIdFor`).
   * @return The ids of the songs that now belong to a level.
   */
  public function convertWeeks(songIds:Map<String, String>):Array<String>
  {
    var placed:Array<String> = [];
    var weeksDir:String = Path.join([root, 'weeks']);
    if (!FileSystem.exists(weeksDir) || !FileSystem.isDirectory(weeksDir)) return placed;

    var files:Array<String> = FileSystem.readDirectory(weeksDir).filter(f -> StringTools.endsWith(f.toLowerCase(), '.json'));
    files.sort((a, b) -> a < b ? -1 : (a > b ? 1 : 0));

    for (file in files)
    {
      try
      {
        var weekId:String = Path.withoutExtension(file);
        var week:Null<Dynamic> = readJson(Path.join([weeksDir, file]));
        if (week == null) continue;

        var ids:Array<String> = [];
        for (entry in array(Reflect.field(week, 'songs')))
        {
          var songName:Null<String> = Std.isOfType(entry, String) ? cast entry : str(array(entry)[0]);
          if (songName == null) continue;
          var id:Null<String> = songIds.get(FnfEngineLibrary.songIdFor(songName));
          if (id != null && ids.indexOf(id) < 0 && placed.indexOf(id) < 0) ids.push(id);
        }
        if (ids.length == 0) continue;

        var levelId:String = slug + '-' + FnfEngineLibrary.songIdFor(weekId);

        // The title image of the story menu: `images/storymenu/<week file name>.png`.
        var title:Null<String> = null;
        var titleSrc:String = Path.join([root, 'images', 'storymenu', weekId + '.png']);
        if (FileSystem.exists(titleSrc))
        {
          copyFile(titleSrc, Path.join([modDir, 'images', 'storymenu', 'titles', levelId + '.png']));
          title = 'storymenu/titles/' + levelId;
        }

        var levelName:String = str(Reflect.field(week, 'storyName')) ?? str(Reflect.field(week, 'weekName')) ?? weekId;
        writeJson(Path.join([modDir, 'data', 'levels', levelId + '.json']), {
          version: LEVEL_VERSION,
          name: levelName,
          titleAsset: title ?? 'storymenu/titles/tutorial',
          props: [],
          background: '#F9CF51',
          // Only weeks that have their own title image are offered in Story Mode. All songs are in Freeplay either way.
          visible: title != null && Reflect.field(week, 'hideStoryMode') != true,
          songs: ids
        });
        placed = placed.concat(ids);
      }
      catch (e:Dynamic)
      {
        trace('[PsychModConverter] Could not convert the week "$file" of "$name": $e');
      }
    }
    return placed;
  }

  // ---------------------------------------------------------------------------------------------------------------
  // Lua scripts
  // ---------------------------------------------------------------------------------------------------------------

  var assetsCopied:Bool = false;

  /**
   * The Psych stage each song used, before it was replaced by the converted one's id.
   */
  public final songStages:Map<String, String> = [];

  /**
   * Copy the Lua scripts that run with a song to `psych-scripts/<song id>/` (see `PsychLuaHandler`): the mod's global scripts
   * (`scripts/*.lua`) and the song's own (`data/<song>/*.lua`, next to its chart).
   * The images and sounds of the mod are copied too, since scripts load them by name.
   * Without Lua support in the build these files just sit there, they are never loaded.
   */
  public function copyScripts(songId:String, songDir:String):Void
  {
    try
    {
      var found:Array<{src:String, name:String}> = [];
      for (entry in luaFiles(Path.join([root, 'scripts'])))
        found.push({src: entry, name: '0-' + Path.withoutDirectory(entry)});
      for (entry in luaFiles(songDir))
        found.push({src: entry, name: '1-' + Path.withoutDirectory(entry)});

      // The script of the song's stage (`stages/<name>.lua`) runs after the others.
      var stageName:Null<String> = songStages.get(songId);
      if (stageName != null)
      {
        var stageScript:String = Path.join([root, 'stages', stageName + '.lua']);
        if (FileSystem.exists(stageScript)) found.push({src: stageScript, name: '2-stage-' + stageName + '.lua'});
      }
      if (found.length == 0) return;

      var target:String = Path.join([modDir, 'psych-scripts', songId]);
      for (script in found)
        copyFile(script.src, Path.join([target, script.name]));
      File.saveContent(Path.join([target, '_mod.txt']), slug);

      if (!assetsCopied)
      {
        assetsCopied = true;
        copyTree(Path.join([root, 'images']), Path.join([modDir, 'images', slug]), ['png', 'jpg', 'xml', 'json', 'txt']);
        copyTree(Path.join([root, 'sounds']), Path.join([modDir, 'sounds', slug]), ['ogg']);
      }
    }
    catch (e:Dynamic)
    {
      trace('[PsychModConverter] Could not copy the scripts of "$songId": $e');
    }
  }

  static function luaFiles(dir:String):Array<String>
  {
    var files:Array<String> = [];
    if (!FileSystem.exists(dir) || !FileSystem.isDirectory(dir)) return files;

    var names:Array<String> = FileSystem.readDirectory(dir).filter(f -> StringTools.endsWith(f.toLowerCase(), '.lua'));
    names.sort((a, b) -> a < b ? -1 : (a > b ? 1 : 0));
    for (name in names)
      files.push(Path.join([dir, name]));
    return files;
  }

  /**
   * Copy a folder and what is inside it, keeping only the files with these extensions.
   */
  static function copyTree(src:String, dst:String, extensions:Array<String>):Void
  {
    if (!FileSystem.exists(src) || !FileSystem.isDirectory(src)) return;

    for (entry in FileSystem.readDirectory(src))
    {
      var from:String = Path.join([src, entry]);
      if (FileSystem.isDirectory(from)) copyTree(from, Path.join([dst, entry]), extensions);
      else if (extensions.indexOf(Path.extension(entry).toLowerCase()) >= 0) copyFile(from, Path.join([dst, entry]));
    }
  }

  // ---------------------------------------------------------------------------------------------------------------
  // Files and values
  // ---------------------------------------------------------------------------------------------------------------

  /**
   * Copy `images/<image>.png` and its atlas (`.xml`) into the generated mod, under the mod's own folder.
   * @return The V-Slice asset path (relative to `images/`), or `null` if the image doesn't exist.
   */
  function copyImage(image:String):Null<String>
  {
    if (image.indexOf('..') >= 0) return null;

    var src:String = Path.join([root, 'images', image + '.png']);
    if (!FileSystem.exists(src)) return null;

    var asset:String = slug + '/' + image;
    copyFile(src, Path.join([modDir, 'images', asset + '.png']));

    var atlas:String = Path.join([root, 'images', image + '.xml']);
    if (FileSystem.exists(atlas)) copyFile(atlas, Path.join([modDir, 'images', asset + '.xml']));
    return asset;
  }

  static function copyFile(src:String, dst:String):Void
  {
    createDirectories(Path.directory(dst));
    File.copy(src, dst);
  }

  static function writeJson(path:String, data:Dynamic):Void
  {
    createDirectories(Path.directory(path));
    File.saveContent(path, Json.stringify(data, null, '  '));
  }

  static function createDirectories(path:String):Void
  {
    var current:String = '';
    for (part in path.split('/'))
    {
      current = current == '' ? (part == '' ? '/' : part) : Path.join([current, part]);
      if (current != '/' && !FileSystem.exists(current)) FileSystem.createDirectory(current);
    }
  }

  static function readJson(path:String):Null<Dynamic>
  {
    if (!FileSystem.exists(path) || FileSystem.isDirectory(path)) return null;
    try
    {
      return Json.parse(FnfEngineImporter.cleanJson(File.getContent(path)));
    }
    catch (e:Dynamic)
    {
      trace('[PsychModConverter] Invalid JSON in $path: $e');
      return null;
    }
  }

  static function array(value:Null<Dynamic>):Array<Dynamic>
  {
    return Std.isOfType(value, Array) ? cast value : [];
  }

  static function str(value:Null<Dynamic>):Null<String>
  {
    if (value == null || !Std.isOfType(value, String)) return null;
    var text:String = cast value;
    return text;
  }

  static function num(value:Null<Dynamic>, fallback:Float):Float
  {
    if (value == null) return fallback;
    var parsed:Float = Std.parseFloat(Std.string(value));
    return Math.isNaN(parsed) ? fallback : parsed;
  }

  /**
   * A `[x, y]` array (as Psych writes positions and offsets).
   */
  static function pair(value:Null<Dynamic>, defaultX:Float = 0, defaultY:Float = 0):Array<Float>
  {
    var values:Array<Dynamic> = array(value);
    return [num(values.length > 0 ? values[0] : null, defaultX), num(values.length > 1 ? values[1] : null, defaultY)];
  }

  static function round(value:Float):Float
  {
    return Math.round(value * 100) / 100;
  }
}
#end
