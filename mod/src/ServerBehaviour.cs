using System;
using System.Diagnostics;
using System.IO;
using Mirror;
using UnityEngine;
using UnityEngine.SceneManagement;

namespace BigWalkServer;

/// <summary>Drives the server: boot, auto-host, then status, autosave and clean stop.</summary>
public class ServerBehaviour : MonoBehaviour
{
    public ServerBehaviour(IntPtr ptr) : base(ptr) { }

    internal static bool BootRequested;
    static bool booted;

    enum State { Waiting, Requested, Up, Joining }
    State state;
    float fallbackAt;
    bool fallbackUsed;
    bool voiceDone;
    bool idle;
    float nextStatus, nextSave;
    int lastPlayers = -1;

    void Update()
    {
        try
        {
            Boot();
            float now = Time.realtimeSinceStartup;

            switch (state)
            {
                case State.Waiting:
                    if (now >= Plugin.StartDelay && NetworkManager.singleton != null)
                    {
                        if (Plugin.Dedicated) RequestAutoHost(now);
                        else StartTestJoin(now);
                    }
                    break;

                case State.Joining:
                    TestClientTick(now);
                    break;

                case State.Requested:
                    // Ready once the world is loaded and the host's own player exists.
                    if (NetworkServer.active && NetworkClient.localPlayer != null)
                    {
                        state = State.Up;
                        nextStatus = now + 5;
                        nextSave = now + Plugin.SaveInterval;
                        Plugin.L.LogInfo($"SERVER READY: listening on UDP {Plugin.Port}, max {Plugin.MaxPlayers} players.");
                    }
                    else if (!fallbackUsed && now >= fallbackAt) StartHostDirectly();
                    break;

                case State.Up:
                    Ghost.Park();
                    DeafenServer();
                    Ghost.Tick(now);
                    Tick(now);
                    break;
            }
        }
        catch (Exception e) { Plugin.L.LogError($"Update: {e}"); }
    }

    /// <summary>Without Steam the game's boot waits forever on the login; load the next scene ourselves.</summary>
    static void Boot()
    {
        if (booted || !BootRequested) return;
        booted = true;
        var found = FindObjectsOfType(Il2CppInterop.Runtime.Il2CppType.Of<PlatformInit>());
        var init = found != null && found.Length > 0 ? found[0].TryCast<PlatformInit>() : null;
        var scene = init?.sceneToLoad;
        if (string.IsNullOrEmpty(scene)) { Plugin.L.LogError("Boot: PlatformInit.sceneToLoad not found."); return; }
        if (SceneManager.GetActiveScene().name == scene) return;
        Plugin.L.LogInfo($"Boot: loading '{scene}' (skipping the Steam login).");
        SceneManager.LoadSceneAsync(scene);
    }

    void RequestAutoHost(float now)
    {
        Host.ApplyEfficiency();
        Host.ApplyPlayerCount();
        BaseManager.AutoHostModeRequested = true; // the game's own "host on load" path
        state = State.Requested;
        fallbackAt = now + 60;
        Plugin.L.LogInfo("Auto host requested.");
    }

    // ------------------------------------------------------------ test client

    float joinDeadline, inWorldAt;

    void StartTestJoin(float now)
    {
        Host.ApplyEfficiency();
        Plugin.L.LogInfo($"TEST: joining {Plugin.TestJoin}:{Plugin.Port}...");
        NetworkMinder.SetToIpTransport();
        Host.SetPort();
        NetworkMinder.SetTransportAndConnect(Plugin.TestJoin);
        state = State.Joining;
        joinDeadline = now + 120;
    }

    void TestClientTick(float now)
    {
        if (inWorldAt == 0 && NetworkClient.localPlayer != null)
        {
            inWorldAt = now;
            Plugin.L.LogInfo($"TEST RESULT: JOINED. In the world as a player; staying {Plugin.TestSeconds:F0} s.");
        }
        if (inWorldAt > 0 && now >= inWorldAt + Plugin.TestSeconds)
        {
            Plugin.L.LogInfo("TEST: done, quitting.");
            Application.Quit();
        }
        if (inWorldAt == 0 && now >= joinDeadline)
        {
            Plugin.L.LogWarning($"TEST RESULT: FAILED. Not in the world after 120 s (connected={NetworkClient.isConnected}).");
            Application.Quit();
        }
    }

    // ------------------------------------------------------------ host

    void StartHostDirectly()
    {
        fallbackUsed = true;
        Plugin.L.LogWarning("Auto host did not start within 60 s; starting the host directly.");
        Host.SelectSave();
        Host.ApplyPlayerCount();
        NetworkMinder.SetToIpTransport();
        Host.ApplyNetworkSettings();
        NetworkMinder.StartHost();
    }

    /// <summary>The server never listens to voice chat: stop decoding it (players still hear each other).</summary>
    void DeafenServer()
    {
        if (voiceDone || Plugin.ServerVoice) return;
        var found = FindObjectsOfType(Il2CppInterop.Runtime.Il2CppType.Of<Dissonance.DissonanceComms>());
        if (found == null || found.Length == 0) return;
        voiceDone = true;
        foreach (var o in found)
        {
            var comms = o.TryCast<Dissonance.DissonanceComms>();
            if (comms == null) continue;
            comms.IsMuted = true;
            comms.IsDeafened = true;
        }
        Plugin.L.LogInfo("Voice: the server is muted and deafened (no voice decoding on the server).");
    }

    void Tick(float now)
    {
        int players = Math.Max(0, NetworkServer.connections.Count - 1); // minus the host's own connection
        if (players != lastPlayers)
        {
            Plugin.L.LogInfo($"Players online: {players}");
            lastPlayers = players;

            // Nobody online: drop to a few frames per second until someone connects.
            bool nowIdle = players == 0 && Plugin.IdleFps > 0;
            if (nowIdle != idle)
            {
                idle = nowIdle;
                Application.targetFrameRate = idle ? Plugin.IdleFps : Plugin.TickRate;
                Plugin.L.LogInfo(idle ? $"Idle: nobody online, running at {Plugin.IdleFps} fps." : $"Players online: back to {Plugin.TickRate} fps.");
            }
        }

        if (Plugin.StatusInterval > 0 && now >= nextStatus)
        {
            nextStatus = now + Plugin.StatusInterval;
            long mb = Process.GetCurrentProcess().WorkingSet64 / (1024 * 1024);
            Plugin.L.LogInfo($"status: players={players} fps={1f / Mathf.Max(Time.unscaledDeltaTime, 0.0001f):F0} mem={mb}MB world='{SaveManager.worldName}'");
        }

        if (Plugin.SaveInterval > 0 && now >= nextSave)
        {
            nextSave = now + Plugin.SaveInterval;
            Save("autosave");
        }

        var stop = Path.Combine(Plugin.ControlDir, "stop");
        if (File.Exists(stop))
        {
            try { File.Delete(stop); } catch { }
            Save("stop requested");
            Plugin.L.LogInfo("Stopping the server.");
            Application.Quit();
        }
    }

    static void Save(string why)
    {
        try
        {
            if (SaveManager.instance?.currentData == null) return;
            SaveManager.WriteCurrentSaveData();
            Plugin.L.LogInfo($"World saved ({why}).");
        }
        catch (Exception e) { Plugin.L.LogWarning($"Save failed ({why}): {e.Message}"); }
    }
}
