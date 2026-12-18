using System.Reflection;
using HarmonyLib;
using Meitou.Data.Gameplay.Dialogue;
using Meitou.Lua;
using Meitou.Simulation;
using Meitou.Simulation.Dialogue;
using Meitou.Simulation.Factions;
using Meitou.Simulation.Population;
using MoonSharp.Interpreter;

namespace TownBuilderMeitou;

/// <summary>
/// Reports each dialogue line whose effects run, for the driving port for_running's "lineSaid" event (an event's outcome: paid, refused, nothing to take).
/// </summary>
[HarmonyPatch(typeof(DialogueSystem), "RunEffects")]
static class LineSaidPatch
{
    static void Postfix(DialogueNode line)
    {
        // every line: which ones matter is the Lua's decision (the queue is kept short in case nothing reads it)
        WorldSnapshotSystem.SaidLines.Enqueue(line.Record.StringId);
        while (WorldSnapshotSystem.SaidLines.Count > 256) WorldSnapshotSystem.SaidLines.TryDequeue(out _);
    }
}
