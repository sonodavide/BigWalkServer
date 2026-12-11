using System;
using System.IO;

namespace BigWalkServer;

/// <summary>
/// Moves the server's worlds out of the game's usual folder (…/AppData/LocalLow/House House/Big Walk/user_data/save_games)
/// into one of our choosing (-savedir), so they never mix with a normal Big Walk install on the same machine
/// and are easy to find and back up.
///
/// IL2CPP inlined SavePlatform.GetSaveGameFolder into its callers (no native call site is left to hook), so the
/// folder itself cannot be moved. Instead the two ways in are patched:
///  - writing: SavePlatform.WriteSaveData asks GetPathForName for the file (hookable): that path is moved into SaveDir;
///  - reading: SaveManager.GetAllSaveDatasInFolder asks GetAllSaveDataJsonsInFolder (hookable) for the worlds,
///    which reads the game's folder: its result is replaced with the worlds in SaveDir.
/// On Linux start-server.sh does not pass -savedir: there the game's folder in the Wine prefix is a link to SAVE_DIR.
/// </summary>
internal static class SaveFolder
{
    const string GameFolderName = "save_games";
    static bool loggedFolder, loggedList, loggedRedirect;

    static string Dir => Plugin.SaveDir.TrimEnd('/', '\\');

    /// <summary>Creates SaveDir and logs it, once.</summary>
    static void Announce()
    {
        if (loggedFolder) return;
        loggedFolder = true;
        try { Directory.CreateDirectory(Dir); } catch (Exception e) { Plugin.L.LogWarning($"Could not create the save folder: {e.Message}"); }
        Plugin.L.LogInfo($"Saves folder: {Dir}");
    }

    /// <summary>Postfix on SavePlatform.GetPathForName: a world file in the game's folder goes to SaveDir instead.</summary>
    public static void RedirectFile(ref string __result)
    {
        if (Plugin.SaveDir == null || string.IsNullOrEmpty(__result)) return;
        try
        {
            string folder = Path.GetDirectoryName(__result);
            if (folder == null || !string.Equals(Path.GetFileName(folder), GameFolderName, StringComparison.OrdinalIgnoreCase)) return;
            if (SamePath(folder, Dir)) return;
            Announce();
            if (!loggedRedirect) { loggedRedirect = true; Plugin.L.LogInfo($"World files go to the saves folder instead of {folder}"); }
            __result = Path.Combine(Dir, Path.GetFileName(__result));
        }
        catch (Exception e) { Plugin.L.LogWarning($"Save path not redirected: {e.Message}"); }
    }

    /// <summary>
    /// Postfix on SavePlatform.GetAllSaveDataJsonsInFolder: the worlds in SaveDir instead of those in the game's folder.
    /// Each file is read with the game's own SavePlatform.TryReadValid, as the original does.
    /// </summary>
    public static void ListFromSaveDir(ref Il2CppSystem.Collections.Generic.List<string> __result)
    {
        if (Plugin.SaveDir == null) return;
        try
        {
            if (!loggedList)
            {
                loggedList = true;
                string sample = __result != null && __result.Count > 0 ? __result[0] : null;
                Plugin.L.LogInfo($"The game's own folder has {__result?.Count ?? 0} world(s)" +
                    (sample == null ? "" : $"; first entry starts with: {sample.Substring(0, Math.Min(40, sample.Length)).Replace('\n', ' ')}"));
            }
            Announce();

            var list = new Il2CppSystem.Collections.Generic.List<string>();
            if (Directory.Exists(Dir))
            {
                foreach (var path in Directory.GetFiles(Dir, "*.sav"))
                {
                    if (SavePlatform.TryReadValid(path, out string content) && !string.IsNullOrEmpty(content)) list.Add(content);
                    else Plugin.L.LogWarning($"Not a valid world file, skipped: {Path.GetFileName(path)}");
                }
            }
            __result = list;
        }
        catch (Exception e) { Plugin.L.LogWarning($"Could not list the worlds in {Plugin.SaveDir}: {e.Message}"); }
    }

    static bool SamePath(string a, string b) =>
        string.Equals(a.TrimEnd('/', '\\').Replace('\\', '/'), b.TrimEnd('/', '\\').Replace('\\', '/'), StringComparison.OrdinalIgnoreCase);
}
