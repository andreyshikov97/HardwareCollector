using System.Runtime.InteropServices;

namespace HwCollector.Installer;

/// <summary>
/// Authenticode signature check through WinVerifyTrust, equivalent to
/// (Get-AuthenticodeSignature -LiteralPath $path).Status -eq 'Valid' from
/// deploy\install.ps1 (1.0.3). Implemented natively so the installer does not
/// depend on PowerShell (and stays AppLocker friendly). Revocation is checked
/// from the local cache only, so the check works on isolated machines.
/// </summary>
public static class Authenticode
{
    private static readonly Guid WinTrustActionGenericVerifyV2 =
        new("00AAC56B-CD44-11d0-8CC2-00C04FC295EE");

    private const uint WtdUiNone = 2;
    private const uint WtdRevokeNone = 0;
    private const uint WtdChoiceFile = 1;
    private const uint WtdStateActionVerify = 1;
    private const uint WtdStateActionClose = 2;
    private const uint WtdRevocationCheckNone = 0x00000010;
    private const uint WtdCacheOnlyUrlRetrieval = 0x00001000;

    [StructLayout(LayoutKind.Sequential)]
    private struct WintrustFileInfo
    {
        public uint CbStruct;
        public IntPtr FilePath;
        public IntPtr FileHandle;
        public IntPtr KnownSubject;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct WintrustData
    {
        public uint CbStruct;
        public IntPtr PolicyCallbackData;
        public IntPtr SipClientData;
        public uint UiChoice;
        public uint RevocationChecks;
        public uint UnionChoice;
        public IntPtr File;
        public uint StateAction;
        public IntPtr StateData;
        public IntPtr UrlReference;
        public uint ProvFlags;
        public uint UiContext;
        public IntPtr SignatureSettings;
    }

    [DllImport("wintrust.dll", ExactSpelling = true, SetLastError = true)]
    private static extern int WinVerifyTrust(IntPtr hwnd, [MarshalAs(UnmanagedType.LPStruct)] Guid actionId, IntPtr data);

    public static bool IsValid(string path)
    {
        if (string.IsNullOrWhiteSpace(path) || !File.Exists(path)) { return false; }

        var filePath = IntPtr.Zero;
        var fileInfoPtr = IntPtr.Zero;
        var dataPtr = IntPtr.Zero;
        var data = new WintrustData();
        try
        {
            filePath = Marshal.StringToHGlobalUni(path);
            var fileInfo = new WintrustFileInfo
            {
                CbStruct = (uint)Marshal.SizeOf<WintrustFileInfo>(),
                FilePath = filePath,
                FileHandle = IntPtr.Zero,
                KnownSubject = IntPtr.Zero,
            };
            fileInfoPtr = Marshal.AllocHGlobal(Marshal.SizeOf<WintrustFileInfo>());
            Marshal.StructureToPtr(fileInfo, fileInfoPtr, false);

            data = new WintrustData
            {
                CbStruct = (uint)Marshal.SizeOf<WintrustData>(),
                UiChoice = WtdUiNone,
                RevocationChecks = WtdRevokeNone,
                UnionChoice = WtdChoiceFile,
                File = fileInfoPtr,
                StateAction = WtdStateActionVerify,
                ProvFlags = WtdRevocationCheckNone | WtdCacheOnlyUrlRetrieval,
            };
            dataPtr = Marshal.AllocHGlobal(Marshal.SizeOf<WintrustData>());
            Marshal.StructureToPtr(data, dataPtr, false);

            var result = WinVerifyTrust(IntPtr.Zero, WinTrustActionGenericVerifyV2, dataPtr);

            // Close the verification state opened by the verify call.
            data.StateAction = WtdStateActionClose;
            Marshal.StructureToPtr(data, dataPtr, false);
            WinVerifyTrust(IntPtr.Zero, WinTrustActionGenericVerifyV2, dataPtr);

            return result == 0;
        }
        catch
        {
            return false;
        }
        finally
        {
            if (dataPtr != IntPtr.Zero) { Marshal.FreeHGlobal(dataPtr); }
            if (fileInfoPtr != IntPtr.Zero) { Marshal.FreeHGlobal(fileInfoPtr); }
            if (filePath != IntPtr.Zero) { Marshal.FreeHGlobal(filePath); }
        }
    }
}
