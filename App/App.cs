// PC Toolkit: one window for all the scripts in this folder.
// Copyright (C) 2026 PC Toolkit contributors. Licensed under the GNU GPL v3.0; see LICENSE.
// Built by App\Build.ps1 with the C# compiler that ships with Windows (C# 5).
// The scripts are stored inside the exe and unpacked to "PC Toolkit data" beside it.
using System;
using System.Collections;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net;
using System.Reflection;
using System.Security.Cryptography;
using System.Security.Principal;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Web.Script.Serialization;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Markup;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;

[assembly: AssemblyTitle("PC Toolkit")]
[assembly: AssemblyProduct("PC Toolkit")]
[assembly: AssemblyVersion("1.2.0.0")]

static class Program
{
    [STAThread]
    static int Main(string[] args)
    {
        try
        {
            string data = Payload.Unpack();
            var app = new Application();
            var main = new MainWindow(data);
            // --render <file.png>: saves a picture of the window and exits (used to check builds).
            if (args.Length == 2 && args[0] == "--render") { main.RenderTo(args[1]); return 0; }
            main.CheckOnceADay();
            app.Run(main.Window);
            return 0;
        }
        catch (Exception ex)
        {
            MessageBox.Show(ex.Message, "PC Toolkit could not start", MessageBoxButton.OK, MessageBoxImage.Error);
            return 1;
        }
    }
}

static class Payload
{
    // Files the user or the SlimBrave updater may change. Written once, then left alone.
    static readonly string[] KeepIfPresent =
    {
        @"SlimBrave\RecommendedSettings.json", @"SlimBrave\SlimBrave.ps1", @"SlimBrave\source.json", @"SlimBrave\LICENSE"
    };

    public static string Unpack()
    {
        string exeFolder = AppDomain.CurrentDomain.BaseDirectory;
        string data = Path.Combine(exeFolder, "PC Toolkit data");
        if (!CanWrite(data))
        {
            data = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "PC Toolkit data");
            if (!CanWrite(data)) throw new IOException("There is nowhere to unpack the scripts. Move PC Toolkit to a folder you can write to.");
        }

        Assembly self = Assembly.GetExecutingAssembly();
        foreach (string name in self.GetManifestResourceNames().Where(n => n.StartsWith("payload/")))
        {
            string relative = name.Substring("payload/".Length).Replace('/', '\\');
            string target = Path.Combine(data, relative);
            bool keep = KeepIfPresent.Contains(relative, StringComparer.OrdinalIgnoreCase);
            if (keep && File.Exists(target)) continue;

            byte[] content;
            using (Stream stream = self.GetManifestResourceStream(name))
            using (var memory = new MemoryStream()) { stream.CopyTo(memory); content = memory.ToArray(); }

            if (File.Exists(target) && Hash(File.ReadAllBytes(target)) == Hash(content)) continue;
            Directory.CreateDirectory(Path.GetDirectoryName(target));
            File.WriteAllBytes(target, content);
        }

        // Bring over the app selection saved by the earlier, unpacked version of these scripts.
        string oldSelection = Path.Combine(exeFolder, @"Scripts\Install-Apps.selection.json");
        string newSelection = Path.Combine(data, @"Scripts\Install-Apps.selection.json");
        if (File.Exists(oldSelection) && !File.Exists(newSelection)) File.Copy(oldSelection, newSelection);
        return data;
    }

    static bool CanWrite(string folder)
    {
        try
        {
            Directory.CreateDirectory(folder);
            string probe = Path.Combine(folder, Guid.NewGuid().ToString("N") + ".tmp");
            File.WriteAllText(probe, "");
            File.Delete(probe);
            return true;
        }
        catch (IOException) { return false; }
        catch (UnauthorizedAccessException) { return false; }
    }

    static string Hash(byte[] bytes)
    {
        using (SHA256 sha = SHA256.Create()) return BitConverter.ToString(sha.ComputeHash(bytes));
    }
}

class Tool
{
    public string Title, Path, Confirm, Tip;
    public bool Admin, KeepOpen, Gui;
    public Dictionary<string, object> Args;
}

class MainWindow
{
    public Window Window;
    readonly string data;
    readonly StackPanel cards;
    readonly TextBlock status;
    readonly JavaScriptSerializer json = new JavaScriptSerializer();
    string lastLog;
    bool aurora;   // the colourful theme; otherwise Nord's blue

    // Nord's Aurora colours, lightened a little so text in them is easy to read.
    // The app installer uses the same ones.
    static readonly string[] AuroraColours = { "#E6929A", "#E3A48E", "#EBCB8B", "#A3BE8C", "#CDA9C7" };
    readonly List<Action> painters = new List<Action>();   // one for each card

    const string Layout = @"
<Window xmlns='http://schemas.microsoft.com/winfx/2006/xaml/presentation' xmlns:x='http://schemas.microsoft.com/winfx/2006/xaml'
        Title='PC Toolkit' Width='860' Height='900' MinWidth='560' MinHeight='420'
        WindowStartupLocation='CenterScreen' FontFamily='Segoe UI' FontSize='13' Background='#2E3440' Foreground='#ECEFF4' UseLayoutRounding='True'>
  <Window.Resources>
        <!-- DARK THEME: scroll bars and tooltips -->
        <Style TargetType='Thumb' x:Key='DarkThumb'>
            <Setter Property='Template'><Setter.Value>
                <ControlTemplate TargetType='Thumb'>
                    <Border x:Name='t' Background='#4C566A' CornerRadius='4' Margin='3'/>
                    <ControlTemplate.Triggers>
                        <Trigger Property='IsMouseOver' Value='True'><Setter TargetName='t' Property='Background' Value='#66748C'/></Trigger>
                    </ControlTemplate.Triggers>
                </ControlTemplate>
            </Setter.Value></Setter>
        </Style>
        <Style TargetType='RepeatButton' x:Key='DarkTrack'>
            <Setter Property='Focusable' Value='False'/>
            <Setter Property='Template'><Setter.Value>
                <ControlTemplate TargetType='RepeatButton'><Border Background='Transparent'/></ControlTemplate>
            </Setter.Value></Setter>
        </Style>
        <Style TargetType='ScrollBar'>
            <Setter Property='Width' Value='14'/>
            <Setter Property='MinWidth' Value='14'/>
            <Setter Property='Template'><Setter.Value>
                <ControlTemplate TargetType='ScrollBar'>
                    <Border Background='#272C36'>
                        <Track x:Name='PART_Track' IsDirectionReversed='True'>
                            <Track.DecreaseRepeatButton><RepeatButton Style='{StaticResource DarkTrack}' Command='ScrollBar.PageUpCommand'/></Track.DecreaseRepeatButton>
                            <Track.IncreaseRepeatButton><RepeatButton Style='{StaticResource DarkTrack}' Command='ScrollBar.PageDownCommand'/></Track.IncreaseRepeatButton>
                            <Track.Thumb><Thumb Style='{StaticResource DarkThumb}'/></Track.Thumb>
                        </Track>
                    </Border>
                </ControlTemplate>
            </Setter.Value></Setter>
            <Style.Triggers>
                <Trigger Property='Orientation' Value='Horizontal'>
                    <Setter Property='Width' Value='Auto'/>
                    <Setter Property='Height' Value='14'/>
                    <Setter Property='MinHeight' Value='14'/>
                    <Setter Property='Template'><Setter.Value>
                        <ControlTemplate TargetType='ScrollBar'>
                            <Border Background='#272C36'>
                                <Track x:Name='PART_Track'>
                                    <Track.DecreaseRepeatButton><RepeatButton Style='{StaticResource DarkTrack}' Command='ScrollBar.PageLeftCommand'/></Track.DecreaseRepeatButton>
                                    <Track.IncreaseRepeatButton><RepeatButton Style='{StaticResource DarkTrack}' Command='ScrollBar.PageRightCommand'/></Track.IncreaseRepeatButton>
                                    <Track.Thumb><Thumb Style='{StaticResource DarkThumb}'/></Track.Thumb>
                                </Track>
                            </Border>
                        </ControlTemplate>
                    </Setter.Value></Setter>
                </Trigger>
            </Style.Triggers>
        </Style>
        <Style TargetType='ToolTip'>
            <Setter Property='Background' Value='#434C5E'/>
            <Setter Property='Foreground' Value='#ECEFF4'/>
            <Setter Property='BorderBrush' Value='#4C566A'/>
        </Style>
    <Style TargetType='Button'>
      <Setter Property='Padding' Value='14,7'/>
      <Setter Property='Margin' Value='0,0,8,8'/>
      <Setter Property='Background' Value='#434C5E'/>
      <Setter Property='BorderBrush' Value='#66748C'/>
      <Setter Property='Foreground' Value='#ECEFF4'/>
      <Setter Property='Cursor' Value='Hand'/>
      <Setter Property='Template'>
        <Setter.Value>
          <ControlTemplate TargetType='Button'>
            <Border x:Name='b' Background='{TemplateBinding Background}' BorderBrush='{TemplateBinding BorderBrush}' BorderThickness='1' CornerRadius='5' Padding='{TemplateBinding Padding}'>
              <ContentPresenter HorizontalAlignment='Center' VerticalAlignment='Center'/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property='IsMouseOver' Value='True'><Setter TargetName='b' Property='Opacity' Value='0.85'/></Trigger>
              <Trigger Property='IsKeyboardFocused' Value='True'><Setter TargetName='b' Property='BorderBrush' Value='White'/></Trigger>
              <Trigger Property='IsEnabled' Value='False'><Setter TargetName='b' Property='Opacity' Value='0.45'/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style TargetType='CheckBox'>
      <Setter Property='Template'><Setter.Value>
        <ControlTemplate TargetType='CheckBox'>
          <DockPanel Background='Transparent'>
            <Border x:Name='box' Width='15' Height='15' Background='#272C36' BorderBrush='#8A96AB' BorderThickness='1' CornerRadius='3' VerticalAlignment='Center' Margin='1,0,6,0'>
              <Path x:Name='tick' Data='M2,6 L5,9.5 L11,2.5' Stroke='#ECEFF4' StrokeThickness='2' Visibility='Collapsed'/>
            </Border>
            <ContentPresenter VerticalAlignment='Center'/>
          </DockPanel>
          <ControlTemplate.Triggers>
            <Trigger Property='IsMouseOver' Value='True'><Setter TargetName='box' Property='BorderBrush' Value='#ECEFF4'/></Trigger>
            <Trigger Property='IsChecked' Value='True'><Setter TargetName='tick' Property='Visibility' Value='Visible'/></Trigger>
            <Trigger Property='IsKeyboardFocused' Value='True'><Setter TargetName='box' Property='BorderBrush' Value='White'/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value></Setter>
    </Style>
  </Window.Resources>
  <DockPanel Background='#2E3440'>
    <Border DockPanel.Dock='Top' Background='#272C36' Padding='24,16'>
      <DockPanel>
        <Button x:Name='Theme' DockPanel.Dock='Right' VerticalAlignment='Center' Margin='16,0,0,0'/>
        <StackPanel>
          <TextBlock Text='PC Toolkit' FontSize='22' FontWeight='SemiBold' Foreground='White'/>
          <TextBlock Text='Free tools to set up, tidy and fine-tune your Windows PC' Foreground='#C3CBD9' Margin='0,2,0,0' TextWrapping='Wrap'/>
        </StackPanel>
      </DockPanel>
    </Border>
    <Border x:Name='Ribbon' DockPanel.Dock='Top' Height='3' Margin='0,-3,0,0'>
      <Border.Background>
        <LinearGradientBrush StartPoint='0,0' EndPoint='1,0'>
          <GradientStop Color='#E6929A' Offset='0'/><GradientStop Color='#E3A48E' Offset='0.25'/><GradientStop Color='#EBCB8B' Offset='0.5'/><GradientStop Color='#A3BE8C' Offset='0.75'/><GradientStop Color='#CDA9C7' Offset='1'/>
        </LinearGradientBrush>
      </Border.Background>
    </Border>
    <Border DockPanel.Dock='Bottom' Background='#272C36' BorderBrush='#434C5E' BorderThickness='0,1,0,0' Padding='24,10,16,2'>
      <DockPanel>
        <StackPanel DockPanel.Dock='Right' Orientation='Horizontal'>
          <Button x:Name='LastLog' ToolTip='See what the last tool you ran did' ToolTipService.ShowOnDisabled='True' Content='Last log' IsEnabled='False'/>
          <Button x:Name='Other' ToolTip='Run a PowerShell script (.ps1) of your own' Content='Run another script...'/>
          <Button x:Name='Folder' ToolTip='Open the folder with your saved settings, logs and scripts' Content='Open data folder'/>
        </StackPanel>
        <TextBlock x:Name='Status' Text='Ready' Foreground='#C3CBD9' VerticalAlignment='Center' TextWrapping='Wrap' Margin='0,0,12,8'/>
      </DockPanel>
    </Border>
    <Border x:Name='UpdateBar' DockPanel.Dock='Top' Background='#3E4F47' BorderBrush='#A3BE8C' BorderThickness='0,0,0,1' Padding='24,10,16,2' Visibility='Collapsed'>
      <DockPanel>
        <StackPanel DockPanel.Dock='Right' Orientation='Horizontal'>
          <Button x:Name='GetUpdate' ToolTip='Open the download page in your browser' Content='Get the update'/>
          <Button x:Name='LaterUpdate' ToolTip='Hide this until the next daily check' Content='Not now'/>
        </StackPanel>
        <TextBlock x:Name='UpdateText' VerticalAlignment='Center' TextWrapping='Wrap' Margin='0,0,12,8'/>
      </DockPanel>
    </Border>
    <ScrollViewer VerticalScrollBarVisibility='Auto'>
      <StackPanel Margin='24,16,24,8'>
        <TextBlock TextWrapping='Wrap' Foreground='#C3CBD9' LineHeight='20' Margin='2,0,0,14'>
          <Run Foreground='#ECEFF4' FontWeight='SemiBold'>New here?</Run> Each box below is a separate tool, and you can use them in any order. Rest the mouse on a button to see what it does. Nothing on your PC changes until you choose or confirm it.<LineBreak/>
          <Run x:Name='Shield' FontFamily='Segoe Fluent Icons, Segoe MDL2 Assets' Foreground='#88C0D0'>&#xEA18;</Run> means Windows will ask for administrator permission first.
        </TextBlock>
        <StackPanel x:Name='Cards'/>
        <WrapPanel Margin='2,2,0,0'>
          <TextBlock x:Name='VersionText' Foreground='#C3CBD9' VerticalAlignment='Center' Margin='0,0,14,8'/>
          <Button x:Name='CheckUpdate' ToolTip='Ask GitHub whether there is a newer version' Content='Check for updates' Padding='10,4'/>
          <CheckBox x:Name='AutoUpdate' ToolTip='Looks on GitHub at most once a day, when you open PC Toolkit. Nothing about you or your PC is included.' Content='Check once a day' Foreground='#C3CBD9' VerticalAlignment='Center' VerticalContentAlignment='Center' Margin='6,0,0,8'/>
        </WrapPanel>
      </StackPanel>
    </ScrollViewer>
  </DockPanel>
</Window>";

    public MainWindow(string dataFolder)
    {
        data = dataFolder;
        Window = (Window)XamlReader.Parse(Layout);
        Window.Height = Math.Min(Window.Height, SystemParameters.WorkArea.Height - 20);   // fit smaller screens
        cards = (StackPanel)Window.FindName("Cards");
        status = (TextBlock)Window.FindName("Status");
        ((Button)Window.FindName("Folder")).Click += delegate { Process.Start("explorer.exe", "\"" + data + "\""); };
        ((Button)Window.FindName("Other")).Click += delegate { RunOther(); };
        ((Button)Window.FindName("LastLog")).Click += delegate
        {
            if (lastLog != null && File.Exists(lastLog)) Process.Start("notepad.exe", "\"" + lastLog + "\"");
        };
        // Dark title bar to match the window (older versions of Windows ignore this).
        Window.SourceInitialized += delegate
        {
            int on = 1;
            try { DwmSetWindowAttribute(new System.Windows.Interop.WindowInteropHelper(Window).Handle, 20, ref on, 4); }
            catch (Exception) { }
        };
        aurora = File.Exists(ThemeFile) && File.ReadAllText(ThemeFile).Trim() == "aurora";
        ((Button)Window.FindName("Theme")).Click += delegate
        {
            aurora = !aurora;
            ApplyTheme();
            try { File.WriteAllText(ThemeFile, aurora ? "aurora" : "nord"); }
            catch (Exception ex) { status.Text = "Your colour choice could not be saved: " + ex.Message; }
        };
        BuildCards();
        ApplyTheme();

        ReadUpdateSettings();
        ((TextBlock)Window.FindName("VersionText")).Text = "PC Toolkit " + Short(Current);
        var auto = (CheckBox)Window.FindName("AutoUpdate");
        auto.IsChecked = autoCheck;
        auto.Click += delegate { autoCheck = auto.IsChecked == true; SaveUpdateSettings(); };
        ((Button)Window.FindName("CheckUpdate")).Click += delegate { CheckForUpdate(true); };
        ((Button)Window.FindName("GetUpdate")).Click += delegate
        {
            if (newest == null) return;
            try { Process.Start(Releases + "/tag/v" + newest); }
            catch (Exception) { status.Text = "Your browser could not be opened. Go to " + Releases; }
        };
        ((Button)Window.FindName("LaterUpdate")).Click += delegate { newest = null; SaveUpdateSettings(); ShowUpdateBar(); };
    }

    // ---- Updates. This only looks and tells the user: it never downloads or replaces anything.
    const string Releases = "https://github.com/godgeous/pc-toolkit/releases";
    static readonly Version Current = Assembly.GetExecutingAssembly().GetName().Version;
    bool autoCheck = true;
    string lastCheck = "";   // yyyy-MM-dd
    Version newest;          // a newer version found earlier, or null

    string UpdateFile { get { return Path.Combine(data, "updates.txt"); } }

    static string Short(Version v) { return v.Major + "." + v.Minor + (v.Build > 0 ? "." + v.Build : ""); }

    // Three lines: on or off, the day of the last check, and the newer version if there is one.
    void ReadUpdateSettings()
    {
        try
        {
            if (!File.Exists(UpdateFile)) return;
            string[] lines = File.ReadAllLines(UpdateFile);
            autoCheck = lines.Length == 0 || lines[0].Trim() != "off";
            if (lines.Length > 1) lastCheck = lines[1].Trim();
            if (lines.Length > 2) newest = NewerThanThis(lines[2].Trim());
        }
        catch (Exception) { }   // the usual settings apply
    }

    void SaveUpdateSettings()
    {
        try { File.WriteAllLines(UpdateFile, new[] { autoCheck ? "on" : "off", lastCheck, newest == null ? "" : newest.ToString() }); }
        catch (Exception ex) { status.Text = "Your update choice could not be saved: " + ex.Message; }
    }

    // The version in "1.2.0" if it is newer than this app, otherwise null.
    static Version NewerThanThis(string text)
    {
        if (!Regex.IsMatch(text, @"^\d{1,5}\.\d{1,5}\.\d{1,5}$")) return null;
        Version found = new Version(text);
        return found > new Version(Current.Major, Current.Minor, Current.Build) ? found : null;
    }

    void ShowUpdateBar()
    {
        ((Border)Window.FindName("UpdateBar")).Visibility = newest == null ? Visibility.Collapsed : Visibility.Visible;
        if (newest != null)
            ((TextBlock)Window.FindName("UpdateText")).Text = "PC Toolkit " + Short(newest) + " is available. You have " + Short(Current) + ".";
    }

    public void CheckOnceADay()
    {
        if (!autoCheck) return;
        ShowUpdateBar();
        if (lastCheck != DateTime.Now.ToString("yyyy-MM-dd")) CheckForUpdate(false);
    }

    void CheckForUpdate(bool asked)
    {
        var button = (Button)Window.FindName("CheckUpdate");
        button.IsEnabled = false;
        if (asked) status.Text = "Checking for updates...";
        ThreadPool.QueueUserWorkItem(delegate
        {
            string latest = null;
            try { latest = LatestVersion(Releases + "/latest"); }
            catch (Exception) { }   // offline, or GitHub is not answering
            Window.Dispatcher.BeginInvoke((Action)delegate
            {
                button.IsEnabled = true;
                if (latest == null)
                {
                    if (asked) status.Text = "Could not check for updates. Check your internet connection and try again.";
                    return;
                }
                newest = NewerThanThis(latest);
                lastCheck = DateTime.Now.ToString("yyyy-MM-dd");
                SaveUpdateSettings();
                ShowUpdateBar();
                if (asked) status.Text = newest == null ? "You have the latest version." : "PC Toolkit " + Short(newest) + " is available.";
            });
        });
    }

    // GitHub answers this address by pointing to the newest release, whose address ends in its version.
    static string LatestVersion(string address)
    {
        ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12;
        var request = (HttpWebRequest)WebRequest.Create(address);
        request.AllowAutoRedirect = false;
        request.Timeout = 10000;
        request.UserAgent = "PC-Toolkit";
        using (var response = (HttpWebResponse)request.GetResponse())
        {
            Match match = Regex.Match(response.Headers["Location"] ?? "", @"/releases/tag/v(\d+\.\d+\.\d+)$");
            return match.Success ? match.Groups[1].Value : null;
        }
    }

    // Read by the app installer too, so both windows match.
    string ThemeFile { get { return Path.Combine(data, "theme.txt"); } }

    void ApplyTheme()
    {
        var button = (Button)Window.FindName("Theme");
        button.Content = aurora ? "Use Nord blue" : "Use Aurora colours";
        button.ToolTip = aurora ? "Go back to the calmer blue theme" : "Switch to a more colourful theme";
        ((Border)Window.FindName("Ribbon")).Visibility = aurora ? Visibility.Visible : Visibility.Collapsed;
        ((System.Windows.Documents.Run)Window.FindName("Shield")).Foreground = Colour(aurora ? "#CDA9C7" : "#88C0D0");
        foreach (Action paint in painters) paint();
    }

    // A little of one colour mixed into another.
    static Brush Mix(string hex, string into, double amount)
    {
        var a = (Color)ColorConverter.ConvertFromString(hex);
        var b = (Color)ColorConverter.ConvertFromString(into);
        Func<byte, byte, byte> mix = (x, y) => (byte)Math.Round(x * amount + y * (1 - amount));
        return new SolidColorBrush(Color.FromRgb(mix(a.R, b.R), mix(a.G, b.G), mix(a.B, b.B)));
    }

    [System.Runtime.InteropServices.DllImport("dwmapi.dll")]
    static extern int DwmSetWindowAttribute(IntPtr window, int attribute, ref int value, int size);

    static object Get(IDictionary<string, object> map, string key, object fallback)
    {
        object value;
        return map != null && map.TryGetValue(key, out value) && value != null ? value : fallback;
    }

    void BuildCards()
    {
        var root = json.Deserialize<Dictionary<string, object>>(File.ReadAllText(Path.Combine(data, "scripts.json"), Encoding.UTF8));
        var listed = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (Dictionary<string, object> item in (IEnumerable)root["scripts"])
        {
            string title = (string)item["name"];
            listed.Add((string)item["path"]);
            var tools = new List<Tool>();
            var actions = Get(item, "actions", null) as IEnumerable;
            if (actions == null) tools.Add(MakeTool(item, null, (string)Get(item, "button", "Open")));
            else foreach (Dictionary<string, object> action in actions) tools.Add(MakeTool(item, action, (string)action["name"]));
            AddCard(title, (string)Get(item, "description", ""), tools);
        }

        // Any other script dropped into the Scripts folder gets its own card.
        foreach (string file in Directory.GetFiles(Path.Combine(data, "Scripts"), "*.ps1").OrderBy(f => f))
        {
            string relative = @"Scripts\" + Path.GetFileName(file);
            if (listed.Contains(relative)) continue;
            AddCard(Path.GetFileNameWithoutExtension(file), "A script you added to the Scripts folder", new List<Tool>
            {
                new Tool { Title = "Run", Path = file, KeepOpen = true },
                new Tool { Title = "Run as administrator", Path = file, KeepOpen = true, Admin = true }
            });
        }
    }

    Tool MakeTool(Dictionary<string, object> item, Dictionary<string, object> action, string title)
    {
        return new Tool
        {
            Title = title,
            Path = Path.Combine(data, (string)Get(action, "path", item["path"])),
            Admin = (bool)Get(action, "admin", Get(item, "admin", false)),
            KeepOpen = (bool)Get(action, "keepOpen", Get(item, "keepOpen", false)),
            Gui = (bool)Get(action, "gui", Get(item, "gui", false)),
            Confirm = (string)Get(action, "confirm", null),
            Tip = (string)Get(action, "tip", Get(item, "tip", null)),
            Args = Get(action, "args", null) as Dictionary<string, object>
        };
    }

    static Brush Colour(string hex) { return (Brush)new BrushConverter().ConvertFromString(hex); }

    void AddCard(string title, string description, List<Tool> tools)
    {
        var buttons = new WrapPanel { Margin = new Thickness(0, 12, 0, 0) };
        Button main = null;
        for (int i = 0; i < tools.Count; i++)
        {
            Tool tool = tools[i];
            var label = new StackPanel { Orientation = Orientation.Horizontal };
            if (tool.Admin)
                label.Children.Add(new TextBlock { Text = "\uEA18", FontFamily = new FontFamily("Segoe Fluent Icons, Segoe MDL2 Assets"), VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 7, 0) });
            label.Children.Add(new TextBlock { Text = tool.Title });
            var button = new Button { Content = label };
            System.Windows.Automation.AutomationProperties.SetName(button, title + ": " + tool.Title);
            string tip = tool.Tip ?? "";
            if (tool.Admin) tip += (tip == "" ? "" : "\n") + "Windows will ask for administrator permission.";
            if (tip != "")
            {
                button.ToolTip = new TextBlock { Text = tip, TextWrapping = TextWrapping.Wrap, MaxWidth = 360 };
                System.Windows.Automation.AutomationProperties.SetHelpText(button, tip);
            }
            if (i == 0) { main = button; button.Foreground = Colour("#272C36"); }
            button.Click += delegate { Run(title, tool, buttons); };
            buttons.Children.Add(button);
        }

        var body = new StackPanel();
        var heading = new TextBlock { Text = title, FontSize = 16, FontWeight = FontWeights.SemiBold };
        body.Children.Add(heading);
        body.Children.Add(new TextBlock { Text = description, Foreground = Colour("#C3CBD9"), TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 3, 0, 0) });
        body.Children.Add(buttons);
        var card = new Border
        {
            BorderThickness = new Thickness(1), CornerRadius = new CornerRadius(8),
            Padding = new Thickness(18, 14, 18, 6), Margin = new Thickness(0, 0, 0, 12), Child = body
        };
        cards.Children.Add(card);

        string own = AuroraColours[painters.Count % AuroraColours.Length];
        painters.Add(delegate
        {
            main.Background = main.BorderBrush = Colour(aurora ? own : "#88C0D0");
            heading.Foreground = Colour(aurora ? own : "#ECEFF4");
            card.Background = aurora ? Mix(own, "#3B4252", 0.07) : Colour("#3B4252");
            card.BorderBrush = aurora ? Mix(own, "#3B4252", 0.4) : Colour("#434C5E");
        });
    }

    void RunOther()
    {
        var dialog = new Microsoft.Win32.OpenFileDialog { Filter = "PowerShell scripts (*.ps1)|*.ps1", Title = "Choose a script to run" };
        if (dialog.ShowDialog(Window) != true) return;
        MessageBoxResult answer = MessageBox.Show(Window,
            "Only run scripts from sources you trust.\n\n" + dialog.FileName + "\n\nRun it as administrator?\nYes = administrator, No = normal",
            "Run another script", MessageBoxButton.YesNoCancel, MessageBoxImage.Warning, MessageBoxResult.Cancel);
        if (answer == MessageBoxResult.Cancel) return;
        Run(Path.GetFileName(dialog.FileName), new Tool { Title = "Run", Path = dialog.FileName, KeepOpen = true, Admin = answer == MessageBoxResult.Yes }, null);
    }

    void Run(string card, Tool tool, Panel buttons)
    {
        if (tool.Confirm != null && MessageBox.Show(Window, tool.Confirm + "\n\nContinue?", tool.Title,
            MessageBoxButton.YesNo, MessageBoxImage.Warning, MessageBoxResult.No) != MessageBoxResult.Yes) return;

        string logs = Path.Combine(data, "Logs");
        Directory.CreateDirectory(logs);
        string log = Path.Combine(logs, DateTime.Now.ToString("yyyy-MM-dd_HH-mm-ss") + "_" + Path.GetFileNameWithoutExtension(tool.Path) + ".log");

        var line = new StringBuilder("-NoProfile -ExecutionPolicy Bypass -STA");
        line.AppendFormat(" -File \"{0}\" -RunnerScriptPath \"{1}\" -RunnerLogPath \"{2}\"", Path.Combine(data, "Launcher-Runner.ps1"), tool.Path, log);
        if (tool.Args != null) line.Append(" -RunnerArgs ").Append(EncodeArgs(tool.Args));
        if (tool.Gui) line.Append(" -RunnerGui");
        else if (tool.KeepOpen) line.Append(" -RunnerKeepOpen");

        var start = new ProcessStartInfo
        {
            FileName = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), @"System32\WindowsPowerShell\v1.0\powershell.exe"),
            Arguments = line.ToString(),
            WorkingDirectory = data,
            UseShellExecute = true,
            // Scripts with their own window do not need a console showing behind it.
            WindowStyle = tool.Gui ? ProcessWindowStyle.Hidden : ProcessWindowStyle.Normal
        };
        if (tool.Admin) start.Verb = "runas";

        string name = card + (buttons != null && buttons.Children.Count == 1 || tool.Title == "Open" || tool.Title == "Run" ? "" : " - " + tool.Title);
        Process process;
        try { process = Process.Start(start); }
        catch (Win32Exception ex)
        {
            status.Text = ex.NativeErrorCode == 1223 ? name + " was not started: permission was declined." : name + " could not start: " + ex.Message;
            return;
        }

        if (buttons != null) buttons.IsEnabled = false;
        status.Text = name + " is running...";
        EventHandler finished = null;
        bool done = false;
        finished = delegate
        {
            Window.Dispatcher.BeginInvoke((Action)delegate
            {
                if (done) return;
                done = true;
                if (buttons != null) buttons.IsEnabled = true;
                lastLog = log;
                ((Button)Window.FindName("LastLog")).IsEnabled = File.Exists(log);
                int code;
                try { code = process.ExitCode; }
                catch (Exception) { status.Text = name + " has closed."; return; }   // Windows can hide an administrator program's result
                status.Text = code == 0 ? name + " finished." : name + " ended with a problem (code " + code + "). See the last log.";
            });
        };
        process.Exited += finished;
        try
        {
            process.EnableRaisingEvents = true;
            if (process.HasExited) finished(null, null);
        }
        catch (Exception)
        {
            // Windows would not let us watch the program, so do not leave its buttons disabled.
            if (buttons != null) buttons.IsEnabled = true;
            status.Text = name + " was started.";
        }
    }

    string EncodeArgs(Dictionary<string, object> args)
    {
        var filled = new Dictionary<string, object>();
        foreach (KeyValuePair<string, object> pair in args)
        {
            string text = pair.Value as string;
            filled[pair.Key] = text == null ? pair.Value : text
                .Replace("{LocalAppData}", Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData))
                .Replace("{UserSid}", WindowsIdentity.GetCurrent().User.Value);
        }
        return Convert.ToBase64String(Encoding.UTF8.GetBytes(json.Serialize(filled)));
    }

    public void RenderTo(string file)
    {
        Window.WindowStartupLocation = WindowStartupLocation.Manual;
        Window.Left = -4000;
        Window.ShowActivated = false;
        Window.Show();
        Window.Dispatcher.Invoke((Action)delegate { }, DispatcherPriority.ApplicationIdle);
        var content = (FrameworkElement)Window.Content;
        var bitmap = new RenderTargetBitmap((int)content.ActualWidth * 2, (int)content.ActualHeight * 2, 192, 192, PixelFormats.Pbgra32);
        bitmap.Render(content);
        var encoder = new PngBitmapEncoder();
        encoder.Frames.Add(BitmapFrame.Create(bitmap));
        using (FileStream stream = File.Create(file)) encoder.Save(stream);
        Window.Close();
    }
}
