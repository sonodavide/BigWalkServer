using System;
using System.Collections.Generic;
using kcp2k;
using Mirror;
using UnityEngine;

namespace BigWalkServer;

/// <summary>World selection and network settings for the dedicated host.</summary>
internal static class Host
{
    static bool saveSelected;

    /// <summary>Points the game's SaveManager at the world to host (creating it if needed).</summary>
    public static void SelectSave()
    {
        if (saveSelected) return;
        try
        {
            var mgr = SaveManager.instance;
            if (mgr == null) { Plugin.L.LogWarning("SelectSave: SaveManager not ready yet."); return; }

            var all = SaveManager.GetAllSaveDatasInFolder();
            var names = new List<string>();
            SaveData exact = null, prefix = null, newest = null;
            string want = Plugin.World?.Trim();

            if (all != null)
            {
                for (int i = 0; i < all.Count; i++)
                {
                    var s = all[i];
                    if (s == null) continue;
                    var n = (s.slotName ?? "").Trim();
                    names.Add(n);
                    if (newest == null || s.lastPlayedTimeAsLong > newest.lastPlayedTimeAsLong) newest = s;
                    if (want == null) continue;
                    if (exact == null && string.Equals(n, want, StringComparison.OrdinalIgnoreCase)) exact = s;
                    if (prefix == null && n.StartsWith(want, StringComparison.OrdinalIgnoreCase)) prefix = s;
                }
            }
            Plugin.L.LogInfo($"Saves on disk: [{string.Join(" | ", names)}]");

            SaveData pick = want == null ? newest : (exact ?? prefix);
            bool created = false;
            if (pick == null)
            {
                pick = new SaveData
                {
                    slotName = want ?? "Server World",
                    password = Plugin.Password,
                    filenameUid = Guid.NewGuid().ToString("N").Substring(0, 16),
                    lastPlayedTimeAsLong = DateTime.Now.Ticks,
                };
                created = true;
            }

            if (Plugin.Password.Length > 0) pick.password = Plugin.Password;
            mgr.currentData = pick;
            saveSelected = true;

            if (created)
            {
                try { SaveManager.WriteCurrentSaveData(); }
                catch (Exception e) { Plugin.L.LogWarning($"New world not written yet (the game will on its first save): {e.Message}"); }
                Plugin.L.LogInfo($"New world created: '{pick.slotName}' uid={pick.filenameUid}");
            }
            else Plugin.L.LogInfo($"Hosting world '{pick.slotName}' uid={pick.filenameUid}");
        }
        catch (Exception e) { Plugin.L.LogError($"SelectSave failed: {e}"); }
    }

    /// <summary>Sets the player count the world is tuned for (the Host menu's 2/3/4 choice).</summary>
    public static void ApplyPlayerCount()
    {
        try
        {
            var dev = DevSettings.currentSettings;
            if (dev == null) { Plugin.L.LogWarning("playerCount not set: DevSettings not loaded."); return; }
            var pc = (PlayerCount)Enum.Parse(typeof(PlayerCount), "PlayerCount" + Plugin.Players);
            if (dev.playerCount != pc)
            {
                dev.playerCount = pc;
                Plugin.L.LogInfo($"Player count set to {Plugin.Players}.");
            }
        }
        catch (Exception e) { Plugin.L.LogWarning($"playerCount not set: {e.Message}"); }
    }

    /// <summary>Everything the host needs right before Mirror starts listening.</summary>
    public static void PrepareHost()
    {
        SelectSave();
        ApplyPlayerCount();
        ApplyNetworkSettings();
    }

    static string lastNetLog;

    /// <summary>Port, IPv4-only socket, password and connection limit.</summary>
    public static void ApplyNetworkSettings()
    {
        try
        {
            var kcp = SetPort();
            if (Plugin.Password.Length > 0) NetworkMinder.SetServerPassword(Plugin.Password);
            // Mirror counts the host's own connection too: one extra slot so it never takes a real player's place.
            if (NetworkManager.singleton != null) NetworkManager.singleton.maxConnections = Plugin.MaxPlayers + 1;
            if (NetworkManager.singleton != null) NetworkManager.singleton.sendRate = Plugin.SendRate;
            NetworkServer.tickRate = Plugin.SendRate;

            var line = $"Network: port={(kcp != null ? kcp.port.ToString() : "?")} dualMode={(kcp != null && kcp.DualMode)} maxConnections={NetworkManager.singleton?.maxConnections} sendRate={NetworkManager.singleton?.sendRate} password={(Plugin.Password.Length > 0 ? "set" : "none")}";
            if (line != lastNetLog) { Plugin.L.LogInfo(line); lastNetLog = line; }
        }
        catch (Exception e) { Plugin.L.LogError($"ApplyNetworkSettings failed: {e}"); }
    }

    /// <summary>Sets the KCP port and a plain IPv4 socket (what works reliably under Wine).</summary>
    public static KcpTransport SetPort()
    {
        var kcp = FindKcp();
        if (kcp == null) { Plugin.L.LogWarning("No KcpTransport found; port left as the game set it."); return null; }
        kcp.port = (ushort)Plugin.Port;
        kcp.DualMode = false;
        return kcp;
    }

    public static KcpTransport FindKcp()
    {
        var active = Transport.active;
        var kcp = active != null ? active.TryCast<KcpTransport>() : null;
        if (kcp != null) return kcp;
        var found = UnityEngine.Object.FindObjectsOfType(Il2CppInterop.Runtime.Il2CppType.Of<KcpTransport>());
        return found != null && found.Length > 0 ? found[0].TryCast<KcpTransport>() : null;
    }

    /// <summary>Low frame rate, no vsync, no audio: a server has nobody watching.</summary>
    public static void ApplyEfficiency()
    {
        // Unity writes a stack trace after every log line; on a server that is mostly disk I/O for nothing.
        Application.SetStackTraceLogType(LogType.Log, StackTraceLogType.None);
        Application.SetStackTraceLogType(LogType.Warning, StackTraceLogType.None);
        QualitySettings.vSyncCount = 0;
        Application.targetFrameRate = Plugin.TickRate;
        Application.runInBackground = true;
        AudioListener.volume = 0f;
        if (Plugin.PhysicsHz > 0)
        {
            Time.fixedDeltaTime = 1f / Plugin.PhysicsHz;
            Time.maximumDeltaTime = 0.1f;
        }
        Plugin.L.LogInfo($"Efficiency: fps={Application.targetFrameRate} physicsHz={1f / Time.fixedDeltaTime:F0} batchMode={Application.isBatchMode} graphics={SystemInfo.graphicsDeviceType}");
    }
}
