using System;

namespace BigWalkServer;

/// <summary>
/// Text-chat commands for the [Server] player. Any player types them in Big Walk's normal text chat:
///   !tp      [Server] comes to you
///   !follow  [Server] keeps coming back to you when you walk away
///   !stay    [Server] stops following and stays where it is
///   !help    lists the commands
/// Commands are not shown to the other players; normal messages pass through untouched.
///
/// How: a client's chat line reaches the server as PlayerNetworking.CmdSendTextChatMessage, which the
/// server runs on the sender's own PlayerNetworking. Patching it tells us who wrote what, and where they are.
/// </summary>
internal static class ChatCommands
{
    /// <summary>Harmony prefix on PlayerNetworking.UserCode_CmdSendTextChatMessage__String (server side).</summary>
    public static bool OnChat(PlayerNetworking __instance, string message)
    {
        try
        {
            var text = message?.Trim();
            if (string.IsNullOrEmpty(text) || text[0] != '!') return true; // normal chat

            var sender = __instance.GetComponent<PlayerCharacter>();
            if (sender == null || sender == Ghost.Player) return true;
            var who = Ghost.NameOf(sender);
            var cmd = text.Split(' ', 2)[0].ToLowerInvariant();

            switch (cmd)
            {
                case "!tp":
                    Ghost.Stay();
                    if (Ghost.TeleportTo(sender)) Ghost.Say("here!");
                    Plugin.L.LogInfo($"Chat: {who} used !tp");
                    return false;

                case "!follow":
                    Ghost.Follow(sender);
                    Ghost.TeleportTo(sender);
                    Ghost.Say($"following {who}");
                    Plugin.L.LogInfo($"Chat: {who} used !follow");
                    return false;

                case "!stay":
                    Ghost.Stay();
                    Ghost.Say("staying here");
                    Plugin.L.LogInfo($"Chat: {who} used !stay");
                    return false;

                case "!help":
                    Ghost.Say("!tp  !follow  !stay");
                    return false;

                default:
                    return true; // not ours: let it through as a normal message
            }
        }
        catch (Exception e)
        {
            Plugin.L.LogWarning($"Chat command failed: {e.Message}");
            return true;
        }
    }
}
