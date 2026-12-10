using System;
using Mirror;
using UnityEngine;

namespace BigWalkServer;

/// <summary>
/// The host's own player ("[Server]"). Big Walk has no player-less host, so the server keeps one:
/// frozen, named [Server], and movable with chat commands (see <see cref="ChatCommands"/>).
/// </summary>
internal static class Ghost
{
    internal static PlayerCharacter Player;
    static PlayerCharacter following;
    static float nextFollowCheck;

    const float FollowDistance = 25f; // re-teleport when the followed player is farther than this (metres)

    /// <summary>Finds the host player once it exists, freezes it and names it. Returns true when done.</summary>
    public static bool Park()
    {
        if (Player != null) return true;
        var id = NetworkClient.localPlayer;
        if (id == null) return false;

        var pc = id.GetComponent<PlayerCharacter>();
        if (pc == null) { Plugin.L.LogWarning("No PlayerCharacter on the host player."); return false; }
        Player = pc;
        try
        {
            var rb = pc.rb;
            if (rb != null)
            {
                rb.velocity = Vector3.zero;
                rb.angularVelocity = Vector3.zero;
                // Freeze instead of kinematic: the game keeps setting its velocity, which kinematic bodies reject (log spam).
                rb.constraints = RigidbodyConstraints.FreezeAll;
                rb.useGravity = false;
            }
            var net = pc.playerNetworking;
            if (net != null)
            {
                net.Networkusername = "[Server]";
                net.NetworkmoderationName = "[Server]";
            }
            Plugin.L.LogInfo($"Host player parked at {pc.transform.position}.");
        }
        catch (Exception e) { Plugin.L.LogWarning($"Parking the host player failed: {e.Message}"); }
        return true;
    }

    /// <summary>Puts [Server] just behind <paramref name="target"/> and tells every client at once.</summary>
    public static bool TeleportTo(PlayerCharacter target)
    {
        var g = Player;
        if (g == null || target == null) return false;
        try
        {
            var t = target.transform;
            var pos = t.position - t.forward * 1.5f + Vector3.up * 0.3f;
            var rot = t.rotation;

            var rb = g.rb;
            if (rb != null)
            {
                rb.velocity = Vector3.zero;
                rb.angularVelocity = Vector3.zero;
                rb.position = pos;
                rb.rotation = rot;
            }
            g.transform.SetPositionAndRotation(pos, rot);

            // The host owns this player: the game's own owner sync pushes the new position to all clients.
            var hnt = g.houseNetworkTransform;
            if (hnt != null)
            {
                hnt.targetPosition = pos;
                hnt.targetRotation = rot;
                hnt.OwnerUpdate(true);
            }
            return true;
        }
        catch (Exception e)
        {
            Plugin.L.LogWarning($"Teleport failed: {e.Message}");
            return false;
        }
    }

    public static void Follow(PlayerCharacter target) => following = target;

    public static void Stay() => following = null;

    public static string FollowingName => following != null ? NameOf(following) : null;

    /// <summary>While following, catch up whenever the player has walked away.</summary>
    public static void Tick(float now)
    {
        if (following == null || Player == null || now < nextFollowCheck) return;
        nextFollowCheck = now + 2f;
        try
        {
            if (following.gameObject == null || !following.isActiveAndEnabled) { following = null; return; }
            if (Vector3.Distance(following.transform.position, Player.transform.position) > FollowDistance)
                TeleportTo(following);
        }
        catch { following = null; } // the player left: the object is gone
    }

    /// <summary>Makes [Server] say something in text chat, as any player would.</summary>
    public static void Say(string text)
    {
        try { Player?.playerNetworking?.RpcTextChatMessage(text); }
        catch (Exception e) { Plugin.L.LogWarning($"Chat reply failed: {e.Message}"); }
    }

    public static string NameOf(PlayerCharacter pc)
    {
        try { return pc?.playerNetworking?.Networkusername ?? "?"; } catch { return "?"; }
    }
}
