using System;
using System.Linq;
using System.Reflection;
using HarmonyLib;
using Mirror;

namespace BigWalkServer;

/// <summary>
/// Harmony patches, applied one by one so a game update that renames one method
/// only loses that patch (logged) instead of the whole mod.
/// </summary>
internal static class Patches
{
    static Harmony H;
    static int ok, failed;

    public static void Apply(Harmony harmony)
    {
        H = harmony;

        // --- Boot without Steam -------------------------------------------------
        Skip(typeof(HouseSteamManager), nameof(HouseSteamManager.Initialize));
        Skip(StateMachine(typeof(EOSProjectManager), "AuthenticateUser"), "MoveNext");
        Skip(StateMachine(typeof(EOSProjectManager), "GetSteamAuthToken"), "MoveNext");
        Post(typeof(EOSProjectManager), nameof(EOSProjectManager.Connect), nameof(AfterEosConnect));

        // Steam / Epic background work that only errors without a login.
        Skip(typeof(SteamPresence), "Update");
        Skip(typeof(SteamPresence), "Refresh");
        Skip(typeof(SteamNetworkMonitor), "Update");
        Skip(typeof(HouseSteamManager), nameof(HouseSteamManager.SetSteamStatus));
        Skip(typeof(HouseSteamManager), nameof(HouseSteamManager.ClearSteamStatus));
        Skip(typeof(HouseSteamManager), nameof(HouseSteamManager.PollForFriendGames));
        Skip(typeof(PlayEveryWare.EpicOnlineServices.EOSManager), "Update");
        Skip(typeof(HouseNetworkManager), nameof(HouseNetworkManager.CreateHostEosLobbyAsync));
        Skip(typeof(NetworkMinder), nameof(NetworkMinder.ProcessSteamCommandLine));

        // Local identity: without Steam these fail; answer "[Server]".
        Post(typeof(FriendsPlatform), nameof(FriendsPlatform.TryGetLocalUserIdentifier), nameof(NameFallback));
        Post(typeof(FriendsPlatform), nameof(FriendsPlatform.TryGetLocalModerationName), nameof(NameFallback));
        Post(typeof(FriendsPlatform), nameof(FriendsPlatform.TryGetLocalPlatformId), nameof(IdFallback));
        Post(typeof(HouseNetworkManager), nameof(HouseNetworkManager.GetPlayerName), nameof(ServerName));

        // Visibility: why the game would show an error or quit.
        Pre(typeof(MainMenuManager), nameof(MainMenuManager.ShowErrorMenu), nameof(LogErrorMenu));
        Post(typeof(HouseNetworkManager), nameof(HouseNetworkManager.OnClientConnect), nameof(LogClientConnect));

        if (Plugin.Dedicated)
        {
            // --- Hosting over plain IP (Mirror/KCP) --------------------------
            Pre(typeof(NetworkMinder), nameof(NetworkMinder.SetHostTransport), nameof(BeforeSetHostTransport));
            Post(typeof(NetworkMinder), nameof(NetworkMinder.SetHostTransport), nameof(AfterSetHostTransport));
            Pre(typeof(NetworkManager), nameof(NetworkManager.StartHost), nameof(BeforeStart));
            Pre(typeof(NetworkManager), nameof(NetworkManager.StartServer), nameof(BeforeStart));
            Pre(typeof(HouseNetworkManager), nameof(HouseNetworkManager.OnStartServer), nameof(BeforeStartServer));
            Pre(typeof(NetworkMinder), nameof(NetworkMinder.SetServerPassword), nameof(KeepOurPassword));
            Post(typeof(HouseNetworkManager), nameof(HouseNetworkManager.OnServerAddPlayer), nameof(AfterAddPlayer));

            // Worlds in our own folder (-savedir) instead of the game's AppData folder.
            // GetSaveGameFolder itself was inlined by IL2CPP: see SaveFolder.
            Patch(typeof(SavePlatform), nameof(SavePlatform.GetAllSaveDataJsonsInFolder), null,
                  new HarmonyMethod(typeof(SaveFolder).GetMethod(nameof(SaveFolder.ListFromSaveDir))));
            Patch(typeof(SavePlatform), nameof(SavePlatform.GetPathForName), null,
                  new HarmonyMethod(typeof(SaveFolder).GetMethod(nameof(SaveFolder.RedirectFile))));

            // Chat commands (!tp, !follow, !stay) for the [Server] player.
            Patch(typeof(PlayerNetworking), "UserCode_CmdSendTextChatMessage__String",
                  new HarmonyMethod(typeof(ChatCommands).GetMethod(nameof(ChatCommands.OnChat))), null);
        }
        else
        {
            // --- Test client: answer the password prompt ourselves ---------
            Pre(typeof(MainMenuManager), nameof(MainMenuManager.ShowPasswordMenu), nameof(AnswerPassword));
            Post(typeof(PasswordMenu), "OnEnable", nameof(AnswerPasswordMenu));
        }

        Plugin.L.LogInfo($"Patches: {ok} applied, {failed} failed.");
    }

    // ---------------------------------------------------------------- helpers

    static Type StateMachine(Type owner, string method) =>
        owner?.GetNestedTypes(BindingFlags.Public | BindingFlags.NonPublic)
             .FirstOrDefault(t => t.Name.StartsWith("_" + method + "_d__"));

    static MethodInfo Target(Type t, string name)
    {
        if (t == null) return null;
        return t.GetMethods(BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Instance | BindingFlags.Static | BindingFlags.DeclaredOnly)
                .FirstOrDefault(m => m.Name == name);
    }

    static void Patch(Type t, string name, HarmonyMethod pre, HarmonyMethod post)
    {
        var target = Target(t, name);
        var label = $"{t?.Name ?? "?"}.{name}";
        if (target == null) { failed++; Plugin.L.LogWarning($"Patch target not found: {label}"); return; }
        try { H.Patch(target, prefix: pre, postfix: post); ok++; }
        catch (Exception e) { failed++; Plugin.L.LogWarning($"Patch failed: {label}: {e.Message}"); }
    }

    static HarmonyMethod M(string name) => new(typeof(Patches).GetMethod(name, BindingFlags.NonPublic | BindingFlags.Static));
    static void Skip(Type t, string name) => Patch(t, name, M(nameof(SkipOriginal)), null);
    static void Pre(Type t, string name, string prefix) => Patch(t, name, M(prefix), null);
    static void Post(Type t, string name, string postfix) => Patch(t, name, null, M(postfix));

    // ---------------------------------------------------------------- patch bodies

    static bool SkipOriginal() => false;

    static void AfterEosConnect() => ServerBehaviour.BootRequested = true;

    static void NameFallback(ref string name, ref bool __result)
    {
        if (!__result || string.IsNullOrEmpty(name)) { name = Plugin.LocalName; __result = true; }
    }

    static void IdFallback(ref ulong platformId, ref bool __result)
    {
        if (!__result || platformId == 0) { platformId = Plugin.Dedicated ? 1UL : 2UL; __result = true; }
    }

    static void ServerName(ref string __result) => __result = Plugin.LocalName;

    static void LogErrorMenu(object[] __args) => Plugin.L.LogWarning($"Game error menu: {(__args.Length > 0 ? __args[0] : "?")}");

    static void LogClientConnect() => Plugin.L.LogInfo("Client connected to the server (transport level).");

    static void BeforeSetHostTransport(NetworkMinder __instance)
    {
        __instance.hostTransportType = NetworkMinder.HostTransportType.Ip;
        Host.PrepareHost();
    }

    static void AfterSetHostTransport() => Host.ApplyNetworkSettings();

    // Mirror opens the socket inside StartHost/StartServer: port and password must be set before.
    static void BeforeStart() => Host.PrepareHost();

    static void BeforeStartServer() => Host.SelectSave();

    // The game sets the password from the save slot; ours (from -password) always wins.
    static void KeepOurPassword(ref string password)
    {
        if (Plugin.Password.Length > 0 && password != Plugin.Password) password = Plugin.Password;
    }

    // Some paths open the password menu directly instead of going through ShowPasswordMenu.
    static void AnswerPasswordMenu(PasswordMenu __instance)
    {
        Plugin.L.LogInfo("Password menu opened; sending -password.");
        Mirror.Authenticators.HouseAuthenticator.SendPassword(Plugin.Password);
        try { __instance.GoToConnectingMenu(); } catch { }
    }

    static bool AnswerPassword()
    {
        Plugin.L.LogInfo("Server asked for a password; sending -password.");
        Mirror.Authenticators.HouseAuthenticator.SendPassword(Plugin.Password);
        return false; // don't open the (invisible) password menu
    }

    static void AfterAddPlayer(NetworkConnectionToClient connectionToClient)
    {
        try
        {
            Plugin.L.LogInfo($"Player joined: conn {connectionToClient?.connectionId} from {connectionToClient?.address}. connections={NetworkServer.connections.Count}");
        }
        catch { }
    }
}
