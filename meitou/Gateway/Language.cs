using Meitou.Localisation;
using MoonSharp.Interpreter;

namespace TownBuilderMeitou;

/// <summary>
/// The Lua finds the player's language the way it does under the original game: it reads the <c>language=</c> line of settings.cfg
/// (shared/texts.lua through for_reading_the_world). Meitou's Lua may only read files inside the mod's folder, so this answers that one read with the game's language and leaves
/// every other path to Meitou's own <c>io.open</c>. The Lua never sees the real file.
/// </summary>
static class Language
{
    const string File = "settings.cfg";

    /// <summary>
    /// The game's language code, such as <c>en_GB</c> or <c>ru_RU</c>.
    /// </summary>
    internal static string Code => Loc.Language.Code;

    /// <summary>
    /// Makes <c>io.open("settings.cfg")</c> give a read-only file holding the language line; the previous <c>io.open</c> (null when the
    /// script has none) serves every other path.
    /// </summary>
    internal static void Install(Script script)
    {
        var io = script.Globals.Get("io");
        if (io.Type != DataType.Table) io = DynValue.NewTable(new Table(script));
        script.Globals["io"] = io;

        var previous = io.Table.Get("open");
        io.Table["open"] = DynValue.NewCallback((context, args) =>
        {
            if (args.Count > 0 && args[0].Type == DataType.String && args[0].String == File) return DynValue.NewTable(LanguageFile(script));
            if (previous.Type == DataType.Nil) return DynValue.NewTuple(DynValue.Nil, DynValue.NewString("not found"));
            return script.Call(previous, [.. Enumerable.Range(0, args.Count).Select(i => args[i])]);
        });
    }

    // a file with the line; read and lines return it once, as the standard file object does
    static Table LanguageFile(Script script)
    {
        string text = "language=" + Code + "\n";
        int position = 0;
        var file = new Table(script);

        DynValue ReadLine()
        {
            if (position >= text.Length) return DynValue.Nil;

            int end = text.IndexOf('\n', position);
            string line = end < 0 ? text[position..] : text[position..end];
            position = end < 0 ? text.Length : end + 1;
            return DynValue.NewString(line);
        }

        DynValue Read(CallbackArguments args)
        {
            string format = args.Count > 1 && args[1].Type == DataType.String ? args[1].String : "*l";
            if (format is not ("*a" or "a")) return ReadLine();

            string rest = text[position..];
            position = text.Length;
            return DynValue.NewString(rest);
        }

        file["read"] = DynValue.NewCallback((_, args) => Read(args));
        file["lines"] = DynValue.NewCallback((_, _) => DynValue.NewCallback((_, _) => ReadLine()));
        file["close"] = DynValue.NewCallback((_, _) => DynValue.True);
        return file;
    }
}
