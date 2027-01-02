using System;
using System.IO;
using System.Globalization;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Automation;
using Windows.Storage.Pickers;

namespace Vylmo;

public partial class App : Application
{
    private PlayerWindow? window;
    public App() => InitializeComponent();
    protected override void OnLaunched(LaunchActivatedEventArgs args)
    {
        window = new PlayerWindow();
        window.Activate();
    }
}

internal sealed partial class PlayerWindow : Window
{
    readonly Border viewport = new();
    readonly Button play = new() { Content = "Play", IsEnabled = false };
    readonly Button open = new() { Content = "Open file…" };
    readonly TextBlock status = new() { Text = "Starting…", VerticalAlignment = VerticalAlignment.Center };
    readonly NavigationViewItem current = new() { Content = "Evening Light", Icon = new SymbolIcon(Symbol.Video) };
    readonly DispatcherTimer timer = new() { Interval = TimeSpan.FromMilliseconds(250) };
    readonly string? testReport = Environment.GetEnvironmentVariable("VYLMO_W1_TEST_REPORT");
    Mpv? player;
    bool closed;

    public PlayerWindow()
    {
        Title = "Vylmo";
        bool mica = Microsoft.UI.Composition.SystemBackdrops.MicaController.IsSupported();
        if (mica) SystemBackdrop = new MicaBackdrop();
        AppWindow.SetIcon(Path.Combine(AppContext.BaseDirectory, "Assets", "Player.ico"));
        AppWindow.Resize(new Windows.Graphics.SizeInt32(1080,640));
        var nav = new NavigationView {
            PaneDisplayMode = NavigationViewPaneDisplayMode.Left,
            IsBackButtonVisible = NavigationViewBackButtonVisible.Collapsed,
            IsPaneToggleButtonVisible = false, IsSettingsVisible = false, IsPaneOpen = true,
            OpenPaneLength = 220, PaneTitle = "Now playing"
        };
        if (!mica && Application.Current.Resources.TryGetValue("ApplicationPageBackgroundThemeBrush", out var background))
            nav.Background = background as Brush;
        nav.MenuItems.Add(current);
        nav.SelectedItem = current;
        var grid = new Grid();
        grid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1,GridUnitType.Star) });
        grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        grid.Children.Add(viewport);
        var bar = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 12, Margin = new Thickness(12) };
        bar.Children.Add(open);
        bar.Children.Add(play);
        bar.Children.Add(status);
        Grid.SetRow(bar,1);
        grid.Children.Add(bar);
        nav.Content = grid;
        Content = nav;
        AutomationProperties.SetName(viewport,"Video");
        AutomationProperties.SetName(status,"Playback status");
        viewport.Loaded += (_,_) => Start();
        viewport.LayoutUpdated += (_,_) => PositionVideo();
        open.Click += async (_,_) => {
            try {
                open.IsEnabled = false;
                var picker = new FileOpenPicker();
                WinRT.Interop.InitializeWithWindow.Initialize(picker, WinRT.Interop.WindowNative.GetWindowHandle(this));
                foreach (var ext in new[] { ".mp4",".mkv",".mov",".webm",".avi",".m4v" }) picker.FileTypeFilter.Add(ext);
                var file = await picker.PickSingleFileAsync();
                if (file != null && !closed) Load(file.Path);
            } catch (Exception ex) { Fail(ex); }
            finally { open.IsEnabled = !closed && player != null; }
        };
        play.Click += (_,_) => {
            try { player?.Toggle(); }
            catch (Exception ex) { Fail(ex); }
        };
        timer.Tick += (_,_) => Update();
        Closed += (_,_) => {
            closed = true;
            timer.Stop();
            player?.Dispose();
            player = null;
        };
    }

    void Start()
    {
        if (closed || player != null) return;
        try {
            player = new Mpv(WinRT.Interop.WindowNative.GetWindowHandle(this));
            viewport.XamlRoot.Changed += (_,_) => PositionVideo();
            PositionVideo();
            Load(Path.Combine(AppContext.BaseDirectory,"Assets","EveningLight.mp4"));
        } catch (Exception ex) { Fail(ex); }
    }

    (int x,int y,int w,int h) bounds;
    void PositionVideo()
    {
        if (player == null || viewport.XamlRoot == null || closed) return;
        var pt = viewport.TransformToVisual(null).TransformPoint(new Windows.Foundation.Point());
        int Px(double dip) => (int)Math.Round(dip * viewport.XamlRoot.RasterizationScale);
        var next = (Px(pt.X),Px(pt.Y),Px(viewport.ActualWidth),Px(viewport.ActualHeight));
        if (bounds == next) return;
        bounds = next;
        player.Resize(bounds.x,bounds.y,bounds.w,bounds.h);
    }

    void Load(string path)
    {
        if (player == null) return;
        player.Open(path);
        string name = Path.GetFileNameWithoutExtension(path);
        current.Content = name;
        Title = name + " — Vylmo";
        status.Text = "Loading…";
        play.IsEnabled = true;
        timer.Start();
    }

    void Update()
    {
        if (player == null) return;
        try {
            player.Poll();
            play.Content = player.Read("eof-reached") == "yes" ? "Replay" :
                player.Read("pause") == "yes" ? "Play" : "Pause";
            string decoder = player.Read("hwdec-current");
            string size = player.Read("width");
            if (size.Length == 0) return;
            string label = decoder switch {
                "d3d11va" => "D3D11VA", "d3d11va-copy" => "D3D11VA (copy)",
                "no" => "Software", "" => "Starting…", _ => decoder
            };
            status.Text = size + " × " + player.Read("height") + "  ·  " + label;
            if (testReport != null && bounds.w > 0 && bounds.h > 0 && player.Read("vo-configured") == "yes"
                && double.TryParse(player.Read("time-pos"),CultureInfo.InvariantCulture,out double t) && t >= 1.5) {
                File.WriteAllText(testReport,"PASS " + status.Text + "  " + player.Read("current-vo") + "  " + t);
                Close();
            }
        } catch (Exception ex) { Fail(ex); }
    }

    void Fail(Exception ex)
    {
        timer.Stop();
        play.IsEnabled = false;
        open.IsEnabled = player != null;
        status.Text = ex.Message;
        ToolTipService.SetToolTip(status,ex.Message);
        if (testReport != null) {
            File.WriteAllText(testReport,"FAIL " + ex.Message);
            Close();
        }
    }
}
