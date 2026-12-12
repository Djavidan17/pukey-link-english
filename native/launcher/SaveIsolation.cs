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
            if (IntPtr.Size != 8) throw new InvalidOperationException("此启动器需要 64 位 Windows。");
            var replacement = Encoding.Unicode.GetBytes(company + "\0");
            if (replacement.Length != OriginalCompany.Length)
                throw new InvalidOperationException("无法生成联机存档目录。");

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
                    throw Failure("无法启动联机游戏副本");
            }
            finally { Marshal.FreeHGlobal(data); }

            var resumed = false;
            try
            {
                RedirectCompany(child.Process, replacement, saveCompanyRva);
                if (ResumeThread(child.Thread) == uint.MaxValue) throw Failure("无法启动已隔离的联机游戏");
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
                throw new InvalidOperationException("无法确认联机进程的存档路径。游戏尚未启动。");

            // The 64-bit PEB stores the base address of the suspended process image at offset 0x10.
            var image = new IntPtr(BitConverter.ToInt64(Read(process, IntPtr.Add(info.Peb, 0x10), 8), 0));
            if (image == IntPtr.Zero || !Read(process, image, 2).SequenceEqual(new byte[] { 0x4D, 0x5A }))
                throw new InvalidOperationException("联机进程的游戏映像无法校验。");
            var address = IntPtr.Add(image, saveCompanyRva);
            if (!Read(process, address, OriginalCompany.Length).SequenceEqual(OriginalCompany))
                throw new InvalidOperationException("当前游戏映像与已验证的存档路径不匹配。");

            uint originalProtection;
            if (!VirtualProtectEx(process, address, (UIntPtr)replacement.Length, ReadWritePage, out originalProtection))
                throw Failure("无法设置独立联机存档");
            try
            {
                UIntPtr written;
                if (!WriteProcessMemory(process, address, replacement, (UIntPtr)replacement.Length, out written) ||
                    written.ToUInt64() != (ulong)replacement.Length)
                    throw Failure("无法设置独立联机存档");
            }
            finally
            {
                uint discarded;
                if (!VirtualProtectEx(process, address, (UIntPtr)replacement.Length, originalProtection, out discarded))
                    throw Failure("无法完成独立存档初始化");
            }
            if (!Read(process, address, replacement.Length).SequenceEqual(replacement))
                throw new InvalidOperationException("独立存档校验失败。游戏尚未启动。");
        }

        private static byte[] Read(IntPtr process, IntPtr address, int length)
        {
            var data = new byte[length];
            UIntPtr bytes;
            if (!ReadProcessMemory(process, address, data, (UIntPtr)length, out bytes) ||
                bytes.ToUInt64() != (ulong)length)
                throw Failure("无法校验联机游戏进程");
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
