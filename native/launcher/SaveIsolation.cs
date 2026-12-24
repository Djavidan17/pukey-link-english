using System;
using System.Collections;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;

namespace PhantomToast.Native
{
    internal static class SaveIsolation
    {
        private const uint CreateSuspended = 0x4;
        private const uint CreateUnicodeEnvironment = 0x400;
        private const uint ReadWritePage = 0x4;
        private static readonly byte[] OriginalCompany = Encoding.Unicode.GetBytes("AllianceArts\0");
        private static readonly Guid LocalAppDataLow = new Guid("A520A1A4-1780-4FF6-BD18-167343C5AF16");

        internal static string CompanyForProfile(string profile)
        {
            var canonical = Path.GetFullPath(profile).TrimEnd('\\').ToUpperInvariant();
            using (var sha = SHA256.Create())
            {
                var digest = sha.ComputeHash(Encoding.Unicode.GetBytes(canonical));
                return "PT" + BitConverter.ToString(digest, 0, 5).Replace("-", "");
            }
        }

        internal static string SaveDirectory(string company, string project)
        {
            IntPtr folder;
            var result = SHGetKnownFolderPath(LocalAppDataLow, 0, IntPtr.Zero, out folder);
            if (result != 0) Marshal.ThrowExceptionForHR(result);
            try
            {
                return Path.Combine(Marshal.PtrToStringUni(folder), company, project);
            }
            finally { Marshal.FreeCoTaskMem(folder); }
        }

        internal static int Start(ProcessStartInfo start, string company, int saveCompanyRva)
        {
            if (IntPtr.Size != 8) throw new InvalidOperationException("This launcher needs 64-bit Windows.");
            var replacement = Encoding.Unicode.GetBytes(company + "\0");
            if (replacement.Length != OriginalCompany.Length)
                throw new InvalidOperationException("Could not create the multiplayer save folder.");

            var environment = new SortedList(StringComparer.OrdinalIgnoreCase);
            foreach (DictionaryEntry setting in start.EnvironmentVariables)
                environment.Add(setting.Key, setting.Value);
            var block = new StringBuilder();
            foreach (DictionaryEntry setting in environment)
                block.Append(setting.Key).Append('=').Append(setting.Value).Append('\0');
            block.Append('\0');

            var startup = new StartupInfo { Size = (uint)Marshal.SizeOf(typeof(StartupInfo)) };
            var command = new StringBuilder("\"" + start.FileName + "\" " + start.Arguments);
            ProcessInfo child;
            var data = Marshal.StringToHGlobalUni(block.ToString());
            try
            {
                if (!CreateProcessW(start.FileName, command, IntPtr.Zero, IntPtr.Zero, false,
                    CreateSuspended | CreateUnicodeEnvironment, data, start.WorkingDirectory, ref startup, out child))
                    throw Failure("Could not start the multiplayer copy of the game");
            }
            finally { Marshal.FreeHGlobal(data); }

            var resumed = false;
            try
            {
                RedirectCompany(child.Process, replacement, saveCompanyRva);
                if (ResumeThread(child.Thread) == uint.MaxValue) throw Failure("Could not start the isolated multiplayer game");
                resumed = true;
                return child.ProcessId;
            }
            finally
            {
                if (!resumed) TerminateProcess(child.Process, 1);
                CloseHandle(child.Thread);
                CloseHandle(child.Process);
            }
        }

        private static void RedirectCompany(IntPtr process, byte[] replacement, int saveCompanyRva)
        {
            BasicProcessInfo info;
            int bytes;
            var status = NtQueryInformationProcess(process, 0, out info, Marshal.SizeOf(typeof(BasicProcessInfo)), out bytes);
            if (status != 0 || info.Peb == IntPtr.Zero)
                throw new InvalidOperationException("Could not confirm the save path of the multiplayer process. The game was not started.");

            // The 64-bit PEB stores the base address of the suspended process image at offset 0x10.
            var image = new IntPtr(BitConverter.ToInt64(Read(process, IntPtr.Add(info.Peb, 0x10), 8), 0));
            if (image == IntPtr.Zero || !Read(process, image, 2).SequenceEqual(new byte[] { 0x4D, 0x5A }))
                throw new InvalidOperationException("Could not verify the game image of the multiplayer process.");
            var address = IntPtr.Add(image, saveCompanyRva);
            if (!Read(process, address, OriginalCompany.Length).SequenceEqual(OriginalCompany))
                throw new InvalidOperationException("The game image does not match the verified save path.");

            uint originalProtection;
            if (!VirtualProtectEx(process, address, (UIntPtr)replacement.Length, ReadWritePage, out originalProtection))
                throw Failure("Could not set up the separate multiplayer save");
            try
            {
                UIntPtr written;
                if (!WriteProcessMemory(process, address, replacement, (UIntPtr)replacement.Length, out written) ||
                    written.ToUInt64() != (ulong)replacement.Length)
                    throw Failure("Could not set up the separate multiplayer save");
            }
            finally
            {
                uint discarded;
                if (!VirtualProtectEx(process, address, (UIntPtr)replacement.Length, originalProtection, out discarded))
                    throw Failure("Could not finish preparing the separate save");
            }
            if (!Read(process, address, replacement.Length).SequenceEqual(replacement))
                throw new InvalidOperationException("The separate save failed verification. The game was not started.");
        }

        private static byte[] Read(IntPtr process, IntPtr address, int length)
        {
            var data = new byte[length];
            UIntPtr bytes;
            if (!ReadProcessMemory(process, address, data, (UIntPtr)length, out bytes) ||
                bytes.ToUInt64() != (ulong)length)
                throw Failure("Could not verify the multiplayer game process");
            return data;
        }

        private static Win32Exception Failure(string message)
        {
            return new Win32Exception(Marshal.GetLastWin32Error(), message);
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct BasicProcessInfo
        {
            private IntPtr reserved1;
            internal IntPtr Peb;
            private IntPtr reserved2;
            private IntPtr reserved3;
            private IntPtr processId;
            private IntPtr reserved4;
        }

        [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
        private struct StartupInfo
        {
            internal uint Size;
            private string reserved;
            private string desktop;
            private string title;
            private uint x, y, xSize, ySize, xCountChars, yCountChars, fillAttribute, flags;
            private ushort showWindow, reservedSize;
            private IntPtr reservedData, input, output, error;
        }

        [StructLayout(LayoutKind.Sequential)]
        private struct ProcessInfo
        {
            internal IntPtr Process;
            internal IntPtr Thread;
            internal int ProcessId;
            private int threadId;
        }

        [DllImport("shell32.dll")]
        private static extern int SHGetKnownFolderPath(
            [MarshalAs(UnmanagedType.LPStruct)] Guid folder, uint flags, IntPtr token, out IntPtr path);

        [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true, ExactSpelling = true)]
        private static extern bool CreateProcessW(string executable, StringBuilder command, IntPtr processAttributes,
            IntPtr threadAttributes, bool inheritHandles, uint flags, IntPtr environment, string currentDirectory,
            ref StartupInfo startup, out ProcessInfo process);

        [DllImport("ntdll.dll")]
        private static extern int NtQueryInformationProcess(
            IntPtr process, int informationClass, out BasicProcessInfo information, int length, out int bytes);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool ReadProcessMemory(
            IntPtr process, IntPtr address, [Out] byte[] data, UIntPtr length, out UIntPtr read);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool WriteProcessMemory(
            IntPtr process, IntPtr address, byte[] data, UIntPtr length, out UIntPtr written);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern bool VirtualProtectEx(
            IntPtr process, IntPtr address, UIntPtr length, uint protection, out uint original);

        [DllImport("kernel32.dll", SetLastError = true)]
        private static extern uint ResumeThread(IntPtr thread);

        [DllImport("kernel32.dll")]
        private static extern bool TerminateProcess(IntPtr process, uint exitCode);

        [DllImport("kernel32.dll")]
        private static extern bool CloseHandle(IntPtr handle);
    }
}
