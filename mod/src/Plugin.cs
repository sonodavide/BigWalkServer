using System;
using System.IO;
using System.Linq;
using BepInEx;
using BepInEx.Logging;
using BepInEx.Unity.IL2CPP;
using HarmonyLib;

namespace BigWalkServer;

/// <summary>
/// Headless dedicated server for Big Walk.
/// Does nothing unless the game is started with -dedicated (or -testjoin), so it is safe to leave installed.
///
/// Server:  "Big Walk.exe" -batchmode -nographics -dedicated -port 7777 -password X -players 4 -maxplayers 4 -world "Name"
/// Test:    "Big Walk.exe" -batchmode -nographics -testjoin 127.0.0.1 -port 7777 -password X [-testseconds 20]
///          joins a server headless, reports in the log whether it got into the world, then quits.
/// </summary>
[BepInPlugin(Guid, Name, Version)]
public class Plugin : BasePlugin
{
    public const string Guid = "bigwalk.server";
    public const string Name = "Big Walk Server";
    public const string Version = "0.4.0";

    internal static ManualLogSource L;

    // Effective settings (command line wins over the config file).
    internal static bool Dedicated;
    internal static string TestJoin;   // address to join in test-client mode
    internal static float TestSeconds;
    internal static int Port;
    internal static string Password;
    internal static int Players;      // 2..4: what the world is tuned for (the game's PlayerCount)
    internal static int MaxPlayers;   // connection limit
    internal static string World;     // save slot name
    internal static string SaveDir;   // where worlds are saved (null = the game's own folder)
    internal static int TickRate;
    internal static int PhysicsHz;
    internal static int IdleFps;
    // Network updates per second. Fixed at 60: what KamRah's Direct Connect uses, and host and players must match.
    internal const int SendRate = 60;
    internal static bool ServerVoice;
    internal static float StartDelay;
    internal static float StatusInterval;
    internal static float SaveInterval;
    internal static string ControlDir;

    internal static bool Headless => Dedicated || TestJoin != null;
    internal static string LocalName => Dedicated ? "[Server]" : "[Test]";

    public override void Load()
    {
        L = Log;
        var args = Environment.GetCommandLineArgs();

        var cDedicated = Config.Bind("Server", "Dedicated", false, "Run as a headless dedicated server. The -dedicated switch does the same.");
        var cPort = Config.Bind("Server", "Port", 7777, "UDP port (-port N).");
        var cPassword = Config.Bind("Server", "Password", "", "Server password, empty = none (-password X).");
        var cPlayers = Config.Bind("Server", "Players", 4, "Player count the world is tuned for, 2-4 (-players N).");
        var cMax = Config.Bind("Server", "MaxPlayers", 0, "Most players connected at once, not counting the server itself (-maxplayers N). 0 = same as Players.");
        var cSaveDir = Config.Bind("Server", "SaveDir", "", "Folder for the server's worlds, as a Windows path (-savedir). Empty = the game's usual AppData folder.");
        var cWorld = Config.Bind("Server", "World", "", "Save slot to host, created if missing (-world \"Name\"). Empty = most recent.");
        var cTick = Config.Bind("Performance", "TickRate", 60, "Server frame rate while players are online (-tickrate N). The server sends at most one network update per frame, so below 60 it can't keep up with the 60/s send rate.");
        var cPhys = Config.Bind("Performance", "PhysicsHz", 30, "Physics steps per second (Unity default 50). 0 = leave the game's value.");
        var cIdle = Config.Bind("Performance", "IdleFps", 5, "Frame rate while nobody is online (0 = always use TickRate).");
        var cVoice = Config.Bind("Performance", "ServerVoice", false, "Let the server decode voice chat. Off saves CPU; players still hear each other.");
        var cDelay = Config.Bind("Timing", "StartDelay", 8f, "Seconds after launch before hosting starts.");
        var cStatus = Config.Bind("Timing", "StatusInterval", 60f, "Seconds between status lines in the log (0 = off).");
        var cSave = Config.Bind("Timing", "SaveInterval", 120f, "Seconds between automatic saves (0 = only the game's own saves).");

        Dedicated = cDedicated.Value || Has(args, "-dedicated");
        TestJoin = Dedicated ? null : ArgStr(args, "-testjoin", null);
        if (!Headless)
        {
            L.LogInfo("Not started with -dedicated: Big Walk Server stays inactive.");
            return;
        }

        Port = ArgInt(args, "-port", cPort.Value);
        Password = ArgStr(args, "-password", cPassword.Value) ?? "";
        Players = Math.Clamp(ArgInt(args, "-players", cPlayers.Value), 2, 4);
        MaxPlayers = ArgInt(args, "-maxplayers", cMax.Value);
        if (MaxPlayers <= 0) MaxPlayers = Players;
        World = ArgStr(args, "-world", cWorld.Value);
        SaveDir = Dedicated ? ArgStr(args, "-savedir", cSaveDir.Value) : null;
        TickRate = ArgInt(args, "-tickrate", cTick.Value);
        TestSeconds = ArgInt(args, "-testseconds", 20);
        PhysicsHz = ArgInt(args, "-physicshz", cPhys.Value);
        IdleFps = ArgInt(args, "-idlefps", cIdle.Value);
        ServerVoice = cVoice.Value;
        StartDelay = cDelay.Value;
        StatusInterval = cStatus.Value;
        SaveInterval = cSave.Value;

        ControlDir = Path.Combine(Paths.BepInExRootPath, "BigWalkServer");
        Directory.CreateDirectory(ControlDir);

        if (Dedicated)
        {
            try { File.Delete(Path.Combine(ControlDir, "stop")); } catch { }
            L.LogInfo($"Dedicated mode. port={Port} players={Players} maxPlayers={MaxPlayers} world='{World ?? "(most recent)"}' password={(Password.Length > 0 ? "set" : "none")}");
            if (Password.Length == 0) L.LogWarning("No password set: anyone who can reach the port can join.");
        }
        else L.LogInfo($"Test client mode: joining {TestJoin}:{Port} password={(Password.Length > 0 ? "set" : "none")}");

        Patches.Apply(new Harmony(Guid));

        if (Dedicated)
        {
            // Ask for the game's own auto-host mode as early as possible; ServerBehaviour asks again once loaded.
            try { BaseManager.AutoHostModeRequested = true; }
            catch (Exception e) { L.LogWarning($"Could not request auto host at load: {e.Message}"); }
        }

        AddComponent<ServerBehaviour>();
    }

    static bool Has(string[] a, string flag) => a.Any(x => string.Equals(x, flag, StringComparison.OrdinalIgnoreCase));

    static string ArgStr(string[] a, string flag, string fallback)
    {
        for (int i = 0; i < a.Length - 1; i++)
            if (string.Equals(a[i], flag, StringComparison.OrdinalIgnoreCase)) return a[i + 1];
        return string.IsNullOrWhiteSpace(fallback) ? null : fallback;
    }

    static int ArgInt(string[] a, string flag, int fallback) =>
        int.TryParse(ArgStr(a, flag, null), out var v) ? v : fallback;
}
