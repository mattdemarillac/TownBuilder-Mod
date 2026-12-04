using System.Numerics;
using HarmonyLib;
using Meitou.Game.Host;
using Silk.NET.GLFW;
using Silk.NET.Windowing;

namespace TownBuilderMeitou;

/// <summary>
/// Edge scrolling on Linux. The game reads the pointer for it in <c>WindowPointer.InWindow</c> through Win32 on Windows and GLFW on macOS
/// only, so on Linux it always reads "no pointer" and the camera never pans at the screen edge. This gives Linux the same GLFW read macOS
/// gets. It only fills in a missing answer, so a game that fixes it itself is left alone.
/// </summary>
static unsafe class LinuxEdgeScrollPatch
{
    static Glfw? api;

    /// <summary>
    /// Applied by hand so that a game version without this method cannot take the town patches down with it.
    /// </summary>
    internal static void Apply(Harmony harmony)
    {
        if (!OperatingSystem.IsLinux()) return;

        try
        {
            harmony.Patch(AccessTools.Method(typeof(WindowPointer), nameof(WindowPointer.InWindow)),
                postfix: new HarmonyMethod(AccessTools.Method(typeof(LinuxEdgeScrollPatch), nameof(Postfix))));
            TownBuilderMod.Log("TownBuilder: edge scrolling enabled on Linux");
        }
        catch (Exception e)
        {
            TownBuilderMod.Log("TownBuilder: edge scrolling patch skipped: " + e.Message);
        }
    }

    static void Postfix(IWindow window, ref Vector2? __result)
    {
        if (__result is not null || !OperatingSystem.IsLinux() || window.Native?.Glfw is not { } native) return;

        var handle = (WindowHandle*)native;
        api ??= Glfw.GetApi();
        if (!api.GetWindowAttrib(handle, WindowAttributeGetter.Focused)) return;

        api.GetCursorPos(handle, out double x, out double y);
        var size = window.Size;
        if (size.X <= 0 || size.Y <= 0) return;

        // the cursor can rest a little past the edge: pin it to the edge, but read nothing when it is truly elsewhere
        const double overshoot = 128;
        if (x < -overshoot || y < -overshoot || x > size.X + overshoot || y > size.Y + overshoot) return;

        x = Math.Clamp(x, 0, size.X);
        y = Math.Clamp(y, 0, size.Y);
        __result = new Vector2((float)(x / size.X), (float)(y / size.Y));
    }
}
