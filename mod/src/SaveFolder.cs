using System;
using System.IO;

namespace BigWalkServer;

/// <summary>
/// Moves the server's worlds out of the game's usual folder (…/AppData/LocalLow/House House/Big Walk/user_data/save_games)
/// into one of our choosing (-savedir), so they never mix with a normal Big Walk install on the same machine
/// and are easy to find and back up.
///
/// The game asks SavePlatform.GetSaveGameFolder() for the folder and SavePlatform.GetPathForName() for each file;
/// both are patched, in case the compiler inlined the first into the second.
/// </summary>
internal static class SaveFolder
{
    static string original;   // the game's own folder, as it returned it
    static bool logged;

    /// <summary>Postfix on SavePlatform.GetSaveGameFolder.</summary>
    public static void RedirectFolder(ref string __result)
    {
        if (Plugin.SaveDir == null || string.IsNullOrEmpty(__result)) return;
        if (original == null && !SamePath(__result, Plugin.SaveDir)) original = __result;

        // Keep the game's own trailing separator, if any: it may build file paths by plain concatenation.
        char last = __result[^1];
        string dir = Plugin.SaveDir.TrimEnd('/', '\\');
        __result = last == '/' || last == '\\' ? dir + last : dir;

        if (!logged)
        {
            logged = true;
            try { Directory.CreateDirectory(dir); } catch (Exception e) { Plugin.L.LogWarning($"Could not create the save folder: {e.Message}"); }
            Plugin.L.LogInfo($"Saves folder: {dir}  (the game's own: {original})");
        }
    }

    /// <summary>Postfix on SavePlatform.GetPathForName: same move, for a single file path.</summary>
    public static void RedirectFile(ref string __result)
    {
        if (Plugin.SaveDir == null || string.IsNullOrEmpty(__result) || original == null) return;
        string from = original.TrimEnd('/', '\\');
        if (__result.StartsWith(from, StringComparison.OrdinalIgnoreCase) && !SamePath(from, Plugin.SaveDir))
            __result = Plugin.SaveDir.TrimEnd('/', '\\') + __result.Substring(from.Length);
    }

    static bool SamePath(string a, string b) =>
        string.Equals(a.TrimEnd('/', '\\').Replace('\\', '/'), b.TrimEnd('/', '\\').Replace('\\', '/'), StringComparison.OrdinalIgnoreCase);
}
