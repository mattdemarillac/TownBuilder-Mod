using System.Reflection;
using System.Text;
using Meitou.Content;

namespace TownBuilderMeitou;

/// <summary>
/// The diagnostic report, as the RE_Kenshi build has it (native/src/report.c): a text of the settings, the mod list and the mod's recent log, with
/// the user and home folder names removed. Nothing is sent without a second press: the first builds and saves the report and says what it
/// holds, a press within <see cref="ConfirmSeconds"/> sends it to the developer's form.
/// </summary>
static class DiagnosticReport
{
    // the developer's Google Form: the same one the RE_Kenshi build posts to
    const string FormId = "1FAIpQLSd19JtT7Pa5Z0WM9qCXaU0h0mztVDn7pkpvbbvuRs38YEsdnw";
    const string Entry = "entry.922763205";
    const int Max = 40000;
    const int ConfirmSeconds = 60;
    const int LogLines = 300;

    static readonly object Gate = new();
    static readonly Queue<string> Recent = new();
    static string? pending;
    static DateTime pendingAt;

    /// <summary>
    /// Keeps the last lines the mod and its Lua wrote, for the report (Meitou writes no log file).
    /// </summary>
    internal static void Remember(string line)
    {
        lock (Gate)
        {
            Recent.Enqueue(line);
            while (Recent.Count > LogLines) Recent.Dequeue();
        }
    }

    /// <summary>
    /// The button. First press: build, save, tell what it holds. Second press soon after: send.
    /// </summary>
    internal static void Press()
    {
        string? toSend = null;
        lock (Gate)
        {
            if (pending is not null && (DateTime.UtcNow - pendingAt).TotalSeconds <= ConfirmSeconds)
            {
                toSend = pending;
                pending = null;
            }
        }

        if (toSend is not null)
        {
            _ = Task.Run(() => Send(toSend));
            return;
        }

        string report;
        string path;
        try
        {
            report = Redact(Build());
            path = Path.Combine(DataFolder.Root, "TownBuilder_report.txt");
            File.WriteAllText(path, report);
        }
        catch (Exception e)
        {
            Say("TownBuilder: the diagnostic report could not be made: " + e.Message);
            return;
        }

        lock (Gate)
        {
            pending = report;
            pendingAt = DateTime.UtcNow;
        }

        Say($"TownBuilder diagnostic report saved to {path}. It holds your mod list, TownBuilder settings and recent logs; your user name and home folder are removed. "
            + $"Press the button again within {ConfirmSeconds} seconds to send it to the developer.");
    }

    static string Build()
    {
        var text = new StringBuilder();
        text.Append("TownBuilder report (Meitou)\n");
        text.Append("mod build: ").Append(File.GetLastWriteTimeUtc(Assembly.GetExecutingAssembly().Location).ToString("yyyy-MM-dd HH:mm")).Append(" UTC\n");
        text.Append("Meitou: ").Append(typeof(GameInstall).Assembly.GetName().Version).Append('\n');
        text.Append("OS: ").Append(Environment.OSVersion).Append('\n');

        text.Append("\n==== settings ====\n");
        var settings = TownBuilderMod.Settings;
        text.Append($"ClickPlacement={settings.ClickPlacement}\nJoinTown={settings.JoinTown}\nTaxVisits={settings.TaxVisits}\n");
        text.Append($"FoodRuns={settings.FoodRuns}\nDeveloperMode={settings.DeveloperMode}\n");

        text.Append("\n==== mods.cfg (load order) ====\n");
        try
        {
            string cfg = Path.Combine(GameInstall.Locate().DataDirectory, "mods.cfg");
            text.Append(Tail(File.ReadAllText(cfg), 6000));
        }
        catch (Exception e)
        {
            text.Append("(not found: ").Append(e.Message).Append(")\n");
        }

        text.Append("\n==== TownBuilder log (newest last) ====\n");
        lock (Gate)
        {
            foreach (string line in Recent) text.Append(line).Append('\n');
        }

        return Tail(text.ToString(), Max);
    }

    static string Tail(string text, int max) => text.Length <= max ? text : text[^max..];

    /// <summary>
    /// The user name and home folder, which a path or a log line may carry, become "user".
    /// </summary>
    static string Redact(string text)
    {
        var names = new HashSet<string>();
        foreach (string? name in new[] { Environment.UserName, Environment.GetEnvironmentVariable("USER"), Environment.GetEnvironmentVariable("USERNAME") })
        {
            if (name is { Length: >= 3 }) names.Add(name);
        }

        foreach (string root in new[] { "/home/", "\\home\\", "/Users/", "\\Users\\" })
        {
            foreach (string path in new[] { Environment.CurrentDirectory, DataFolder.Root })
            {
                int at = path.IndexOf(root, StringComparison.Ordinal);
                if (at < 0) continue;

                string rest = path[(at + root.Length)..];
                int end = rest.IndexOfAny(['/', '\\']);
                string name = end < 0 ? rest : rest[..end];
                if (name.Length >= 3) names.Add(name);
            }
        }

        foreach (string name in names) text = text.Replace(name, "user", StringComparison.Ordinal);
        return text;
    }

    static async Task Send(string report)
    {
        try
        {
            using var http = new HttpClient { Timeout = TimeSpan.FromSeconds(30) };
            http.DefaultRequestHeaders.UserAgent.ParseAdd("TownBuilder");
            using var body = new FormUrlEncodedContent([new KeyValuePair<string, string>(Entry, report)]);
            using var response = await http.PostAsync($"https://docs.google.com/forms/d/e/{FormId}/formResponse", body);
            Say(response.IsSuccessStatusCode
                ? "TownBuilder: report sent. Thank you!"
                : $"TownBuilder: the report could not be sent ({(int)response.StatusCode}). It is saved in {DataFolder.Root}; please attach it manually.");
        }
        catch (Exception e)
        {
            Say($"TownBuilder: the report could not be sent ({e.Message}). It is saved in {DataFolder.Root}; please attach it manually.");
        }
    }

    static void Say(string text)
    {
        TownBuilderMod.Log(text);
        BailiffSystem.Enqueue((world, _) => world.Post(text));
    }
}
