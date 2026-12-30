using System;
using System.Runtime.InteropServices;
using System.Globalization;
using System.ComponentModel;

namespace Vylmo;

// One native child HWND. libmpv owns rendering and scales its output with the host.
internal sealed class Mpv : IDisposable
{
    const string Lib = "libmpv-2.dll";
    private nint host, core;

    [DllImport("user32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
    static extern nint CreateWindowExW(uint ex, string cls, string name, uint style, int x, int y,
        int w, int h, nint parent, nint menu, nint instance, nint data);
    [DllImport("user32.dll")] static extern bool MoveWindow(nint hwnd, int x,int y,int w,int h,bool repaint);
    [DllImport("user32.dll")] static extern bool DestroyWindow(nint hwnd);
    [DllImport(Lib)] static extern nint mpv_create();
    [DllImport(Lib)] static extern int mpv_initialize(nint p);
    [DllImport(Lib)] static extern void mpv_terminate_destroy(nint p);
    [DllImport(Lib)] static extern nint mpv_error_string(int code);
    [DllImport(Lib)] static extern void mpv_free(nint value);
    [DllImport(Lib)] static extern int mpv_set_option_string(nint p,string key,string value);
    [DllImport(Lib)] static extern int mpv_set_property_string(nint p,string key,string value);
    [DllImport(Lib)] static extern nint mpv_get_property_string(nint p,string key);
    [DllImport(Lib)] static extern int mpv_command(nint p, nint[] args);
    [DllImport(Lib)] static extern nint mpv_wait_event(nint p, double timeout);

    static void Check(int code)
    {
        if (code < 0) throw new InvalidOperationException(Marshal.PtrToStringUTF8(mpv_error_string(code)));
    }

    public Mpv(nint parent)
    {
        // WS_CHILD | WS_VISIBLE | WS_CLIPCHILDREN | WS_CLIPSIBLINGS
        host = CreateWindowExW(0,"STATIC","",0x56000000,0,0,1,1,parent,0,0,0);
        if (host == 0) throw new Win32Exception();
        try {
            core = mpv_create();
            if (core == 0) throw new InvalidOperationException("libmpv could not start.");
            void Option(string key,string value) => Check(mpv_set_option_string(core,key,value));
            Option("config","no");
            Option("load-scripts","no");
            Option("ytdl","no");
            Option("autoload-files","no");
            Option("access-references","no");
            Option("demuxer-lavf-o","protocol_whitelist=file");
            Option("wid",host.ToInt64().ToString(CultureInfo.InvariantCulture));
            Option("vo","gpu");
            Option("gpu-api","d3d11");
            Option("gpu-context","d3d11");
            Option("hwdec","d3d11va,d3d11va-copy");
            Option("keep-open","yes");
            Check(mpv_initialize(core));
        } catch { Dispose(); throw; }
    }

    public void Resize(int x,int y,int w,int h) => MoveWindow(host,x,y,Math.Max(1,w),Math.Max(1,h),true);
    public string Read(string key)
    {
        var ptr = mpv_get_property_string(core,key);
        try { return Marshal.PtrToStringUTF8(ptr) ?? ""; }
        finally { if (ptr != 0) mpv_free(ptr); }
    }

    public void Open(string file)
    {
        if (!System.IO.File.Exists(file)) throw new System.IO.FileNotFoundException("File not found.",file);
        var args = new nint[4];
        try {
            args[0] = Marshal.StringToCoTaskMemUTF8("loadfile");
            args[1] = Marshal.StringToCoTaskMemUTF8(file);
            args[2] = Marshal.StringToCoTaskMemUTF8("replace");
            Check(mpv_command(core,args));
            Check(mpv_set_property_string(core,"pause","no"));
        } finally { foreach (var ptr in args) if (ptr != 0) Marshal.FreeCoTaskMem(ptr); }
    }

    public void Toggle()
    {
        if (Read("eof-reached") == "yes") Check(mpv_set_property_string(core,"time-pos","0"));
        Check(mpv_set_property_string(core,"pause", Read("pause") == "yes" ? "no" : "yes"));
    }

    public void Poll()
    {
        while (true) {
            var ev = mpv_wait_event(core,0);
            int kind = Marshal.ReadInt32(ev);
            if (kind == 0) return;
            if (kind == 7) { // MPV_EVENT_END_FILE, data at byte 16 on both 64-bit targets
                var end = Marshal.ReadIntPtr(ev,16);
                if (end != 0 && Marshal.ReadInt32(end) == 4) Check(Marshal.ReadInt32(end,4));
            }
        }
    }

    public void Dispose()
    {
        if (core != 0) { mpv_terminate_destroy(core); core = 0; }
        if (host != 0) { DestroyWindow(host); host = 0; }
    }
}
