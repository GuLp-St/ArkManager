# Long-path (\\?\) multi-threaded ARK: Survival Evolved Workshop mod extractor.
# Bypasses the legacy 260-char MAX_PATH limit in ShooterGameServer.exe's built-in
# -automanagedmods extractor on Windows, with live progress and smart resume.

if (-not ("ArkLongPathModExtractor" -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.Win32.SafeHandles;

public sealed class ArkModExtractResult
{
    public bool Ok { get; set; }
    public int ExtractedFiles { get; set; }
    public int CopiedFiles { get; set; }
    public int SkippedFiles { get; set; }
    public long TotalBytes { get; set; }
    public string ModFilePath { get; set; }
    public string Error { get; set; }
}

public static class ArkLongPathModExtractor
{
    private const uint GENERIC_READ = 0x80000000;
    private const uint GENERIC_WRITE = 0x40000000;
    private const uint FILE_SHARE_READ = 0x00000001;
    private const uint FILE_SHARE_WRITE = 0x00000002;
    private const uint OPEN_EXISTING = 3;
    private const uint CREATE_ALWAYS = 2;
    private const uint FILE_ATTRIBUTE_NORMAL = 0x00000080;
    private const uint FILE_ATTRIBUTE_DIRECTORY = 0x00000010;
    private const uint INVALID_FILE_ATTRIBUTES = 0xFFFFFFFF;
    private const int ERROR_ALREADY_EXISTS = 183;
    private const int GET_FILE_EX_INFO_STANDARD = 0;
    private const int STREAM_BUFFER_SIZE = 262144;
    private const ulong UE4_PACKAGE_CHUNK_MAGIC = 0x000000009E2A83C1UL;

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct FILETIME
    {
        public uint dwLowDateTime;
        public uint dwHighDateTime;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct WIN32_FIND_DATAW
    {
        public uint dwFileAttributes;
        public FILETIME ftCreationTime;
        public FILETIME ftLastAccessTime;
        public FILETIME ftLastWriteTime;
        public uint nFileSizeHigh;
        public uint nFileSizeLow;
        public uint dwReserved0;
        public uint dwReserved1;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)]
        public string cFileName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 14)]
        public string cAlternateFileName;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    private struct WIN32_FILE_ATTRIBUTE_DATA
    {
        public uint dwFileAttributes;
        public FILETIME ftCreationTime;
        public FILETIME ftLastAccessTime;
        public FILETIME ftLastWriteTime;
        public uint nFileSizeHigh;
        public uint nFileSizeLow;
    }

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern IntPtr FindFirstFileW(string lpFileName, out WIN32_FIND_DATAW lpFindFileData);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool FindNextFileW(IntPtr hFindFile, out WIN32_FIND_DATAW lpFindFileData);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool FindClose(IntPtr hFindFile);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool CreateDirectoryW(string lpPathName, IntPtr lpSecurityAttributes);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern uint GetFileAttributesW(string lpFileName);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool GetFileAttributesExW(string lpFileName, int fInfoLevelId, out WIN32_FILE_ATTRIBUTE_DATA lpFileInformation);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern SafeFileHandle CreateFileW(
        string lpFileName,
        uint dwDesiredAccess,
        uint dwShareMode,
        IntPtr lpSecurityAttributes,
        uint dwCreationDisposition,
        uint dwFlagsAndAttributes,
        IntPtr hTemplateFile);

    private static string StripLongPrefix(string path)
    {
        if (string.IsNullOrEmpty(path)) return path;
        if (path.StartsWith(@"\\?\UNC\", StringComparison.OrdinalIgnoreCase))
            return @"\\" + path.Substring(8);
        if (path.StartsWith(@"\\?\", StringComparison.Ordinal))
            return path.Substring(4);
        return path;
    }

    private static string ToLongPath(string path)
    {
        if (string.IsNullOrEmpty(path)) return path;
        if (path.StartsWith(@"\\?\", StringComparison.Ordinal)) return path;
        string p = path.Replace('/', '\\');
        if (p.StartsWith(@"\\", StringComparison.Ordinal))
            return @"\\?\UNC\" + p.Substring(2);
        if (p.Length >= 3 && char.IsLetter(p[0]) && p[1] == ':' && p[2] == '\\')
            return @"\\?\" + p;
        return @"\\?\" + Path.GetFullPath(p);
    }

    private static bool PathExistsLong(string path, out bool isDirectory)
    {
        uint attrs = GetFileAttributesW(ToLongPath(path));
        if (attrs == INVALID_FILE_ATTRIBUTES)
        {
            isDirectory = false;
            return false;
        }
        isDirectory = (attrs & FILE_ATTRIBUTE_DIRECTORY) != 0;
        return true;
    }

    private static bool DirectoryExistsLong(string path)
    {
        bool isDir;
        return PathExistsLong(path, out isDir) && isDir;
    }

    private static bool FileExistsLong(string path)
    {
        bool isDir;
        return PathExistsLong(path, out isDir) && !isDir;
    }

    private static bool GetFileInfoLong(string path, out long fileSize, out ulong lastWriteTicks)
    {
        WIN32_FILE_ATTRIBUTE_DATA data;
        if (!GetFileAttributesExW(ToLongPath(path), GET_FILE_EX_INFO_STANDARD, out data) ||
            (data.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) != 0)
        {
            fileSize = -1;
            lastWriteTicks = 0;
            return false;
        }
        fileSize = (((long)data.nFileSizeHigh) << 32) | data.nFileSizeLow;
        lastWriteTicks = (((ulong)data.ftLastWriteTime.dwHighDateTime) << 32) | data.ftLastWriteTime.dwLowDateTime;
        return true;
    }

    private static string CombinePath(string a, string b)
    {
        a = StripLongPrefix(a).TrimEnd('\\', '/');
        b = b.TrimStart('\\', '/').Replace('/', '\\');
        return a + @"\" + b;
    }

    private static string GetParentDir(string path)
    {
        string clean = StripLongPrefix(path).TrimEnd('\\', '/');
        int idx = clean.LastIndexOf('\\');
        if (idx <= 0) return "";
        if (idx == 2 && clean.Length >= 3 && clean[1] == ':') return clean.Substring(0, 3);
        return clean.Substring(0, idx);
    }

    private static void EnsureDirectoryLong(string dir, ConcurrentDictionary<string, byte> knownDirs)
    {
        string clean = StripLongPrefix(dir).TrimEnd('\\', '/');
        if (string.IsNullOrEmpty(clean) || knownDirs.ContainsKey(clean)) return;
        if (DirectoryExistsLong(clean))
        {
            knownDirs.TryAdd(clean, 1);
            return;
        }

        Stack<string> toCreate = new Stack<string>();
        string cur = clean;
        while (!string.IsNullOrEmpty(cur) && !knownDirs.ContainsKey(cur) && !DirectoryExistsLong(cur))
        {
            toCreate.Push(cur);
            string parent = GetParentDir(cur);
            if (string.IsNullOrEmpty(parent) || string.Equals(parent, cur, StringComparison.OrdinalIgnoreCase))
                break;
            cur = parent;
        }

        while (toCreate.Count > 0)
        {
            string seg = toCreate.Pop();
            if (!CreateDirectoryW(ToLongPath(seg), IntPtr.Zero))
            {
                int err = Marshal.GetLastWin32Error();
                if (err != ERROR_ALREADY_EXISTS && !DirectoryExistsLong(seg))
                    throw new Win32Exception(err, "CreateDirectoryW failed for: " + seg);
            }
            knownDirs.TryAdd(seg, 1);
        }
    }

    private static FileStream OpenReadLong(string path)
    {
        string lp = ToLongPath(path);
        SafeFileHandle h = CreateFileW(lp, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, IntPtr.Zero, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, IntPtr.Zero);
        if (h.IsInvalid)
        {
            int err = Marshal.GetLastWin32Error();
            h.Dispose();
            throw new Win32Exception(err, "OpenReadLong failed for: " + path);
        }
        return new FileStream(h, FileAccess.Read, STREAM_BUFFER_SIZE, false);
    }

    private static FileStream OpenWriteLong(string path)
    {
        string lp = ToLongPath(path);
        SafeFileHandle h = CreateFileW(lp, GENERIC_WRITE, FILE_SHARE_READ, IntPtr.Zero, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, IntPtr.Zero);
        if (h.IsInvalid)
        {
            int err = Marshal.GetLastWin32Error();
            h.Dispose();
            throw new Win32Exception(err, "OpenWriteLong failed for: " + path);
        }
        return new FileStream(h, FileAccess.Write, STREAM_BUFFER_SIZE, false);
    }

    private static List<string> EnumerateFilesLong(string rootDir)
    {
        List<string> results = new List<string>();
        Stack<string> dirs = new Stack<string>();
        dirs.Push(StripLongPrefix(rootDir).TrimEnd('\\', '/'));

        while (dirs.Count > 0)
        {
            string cur = dirs.Pop();
            WIN32_FIND_DATAW fd;
            IntPtr hFind = FindFirstFileW(ToLongPath(cur + @"\*"), out fd);
            if (hFind == new IntPtr(-1))
                continue;
            try
            {
                do
                {
                    string name = fd.cFileName;
                    if (name == "." || name == "..") continue;
                    string full = cur + @"\" + name;
                    if ((fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) != 0)
                        dirs.Push(full);
                    else
                        results.Add(full);
                }
                while (FindNextFileW(hFind, out fd));
            }
            finally
            {
                FindClose(hFind);
            }
        }
        return results;
    }

    private static void ReadExact(Stream stream, byte[] buffer, int count, string path)
    {
        int offset = 0;
        while (offset < count)
        {
            int read = stream.Read(buffer, offset, count - offset);
            if (read <= 0)
                throw new InvalidDataException("Unexpected EOF reading: " + path);
            offset += read;
        }
    }

    private static byte[] ReadAllBytesLong(string path)
    {
        using (FileStream fs = OpenReadLong(path))
        using (MemoryStream ms = new MemoryStream())
        {
            fs.CopyTo(ms);
            return ms.ToArray();
        }
    }

    private static bool TryGetExpectedUncompressedSize(string srcPath, out long expectedSize)
    {
        expectedSize = -1;
        try
        {
            using (FileStream fs = OpenReadLong(srcPath))
            {
                if (fs.Length < 32) return false;
                byte[] hdr = new byte[32];
                ReadExact(fs, hdr, 32, srcPath);
                ulong magic = BitConverter.ToUInt64(hdr, 0);
                if (magic != UE4_PACKAGE_CHUNK_MAGIC) return false;
                ulong totalUncomp = BitConverter.ToUInt64(hdr, 24);
                if (totalUncomp > long.MaxValue) return false;
                expectedSize = (long)totalUncomp;
                return true;
            }
        }
        catch
        {
            return false;
        }
    }

    private static long CopyFileLong(string srcPath, string dstPath, ref long liveBytes)
    {
        using (FileStream src = OpenReadLong(srcPath))
        using (FileStream dst = OpenWriteLong(dstPath))
        {
            byte[] buf = new byte[131072];
            long total = 0;
            int read;
            while ((read = src.Read(buf, 0, buf.Length)) > 0)
            {
                dst.Write(buf, 0, read);
                total += read;
                Interlocked.Add(ref liveBytes, read);
            }
            return total;
        }
    }

    private static long DecompressArkZFile(string srcPath, string dstPath, ref long liveBytes)
    {
        using (FileStream src = OpenReadLong(srcPath))
        using (BinaryReader br = new BinaryReader(src))
        using (FileStream dst = OpenWriteLong(dstPath))
        {
            if (src.Length < 32)
            {
                byte[] rawSmall = new byte[131072];
                long smallTotal = 0;
                int sRead;
                while ((sRead = src.Read(rawSmall, 0, rawSmall.Length)) > 0)
                {
                    dst.Write(rawSmall, 0, sRead);
                    smallTotal += sRead;
                    Interlocked.Add(ref liveBytes, sRead);
                }
                return smallTotal;
            }

            ulong magic = br.ReadUInt64();
            if (magic != UE4_PACKAGE_CHUNK_MAGIC)
            {
                src.Position = 0;
                byte[] rawBuf = new byte[131072];
                long rawTotal = 0;
                int rRead;
                while ((rRead = src.Read(rawBuf, 0, rawBuf.Length)) > 0)
                {
                    dst.Write(rawBuf, 0, rRead);
                    rawTotal += rRead;
                    Interlocked.Add(ref liveBytes, rRead);
                }
                return rawTotal;
            }

            br.ReadUInt64(); // chunkSize
            br.ReadUInt64(); // totalComp
            ulong totalUncomp = br.ReadUInt64();

            List<ulong> compSizes = new List<ulong>();
            ulong sumUncomp = 0;
            while (sumUncomp < totalUncomp)
            {
                if (src.Position + 16 > src.Length)
                    throw new InvalidDataException("Truncated chunk header in: " + srcPath);
                ulong cLen = br.ReadUInt64();
                ulong uLen = br.ReadUInt64();
                if (cLen == 0 || uLen == 0)
                    throw new InvalidDataException("Invalid zero-length chunk in: " + srcPath);
                compSizes.Add(cLen);
                sumUncomp += uLen;
            }

            byte[] compBuf = new byte[140000];
            byte[] outBuf = new byte[131072];
            long totalWritten = 0;

            for (int i = 0; i < compSizes.Count; i++)
            {
                ulong cLenU = compSizes[i];
                if (cLenU > int.MaxValue)
                    throw new InvalidDataException("Chunk too large in: " + srcPath);
                int cLen = (int)cLenU;
                if (cLen > compBuf.Length)
                    compBuf = new byte[cLen];

                ReadExact(src, compBuf, cLen, srcPath);

                if (cLen > 2 && compBuf[0] == 0x78)
                {
                    using (MemoryStream cms = new MemoryStream(compBuf, 2, cLen - 2, false))
                    using (DeflateStream ds = new DeflateStream(cms, CompressionMode.Decompress))
                    {
                        int read;
                        while ((read = ds.Read(outBuf, 0, outBuf.Length)) > 0)
                        {
                            dst.Write(outBuf, 0, read);
                            totalWritten += read;
                            Interlocked.Add(ref liveBytes, read);
                        }
                    }
                }
                else
                {
                    dst.Write(compBuf, 0, cLen);
                    totalWritten += cLen;
                    Interlocked.Add(ref liveBytes, cLen);
                }
            }
            return totalWritten;
        }
    }

    private static string ReadFString(BinaryReader br)
    {
        if (br.BaseStream.Position + 4 > br.BaseStream.Length) return "";
        int len = br.ReadInt32();
        if (len == 0) return "";
        if (len > 0)
        {
            byte[] bytes = br.ReadBytes(len);
            int count = bytes.Length;
            while (count > 0 && bytes[count - 1] == 0) count--;
            return Encoding.UTF8.GetString(bytes, 0, count);
        }
        else
        {
            int byteLen = (-len) * 2;
            byte[] bytes = br.ReadBytes(byteLen);
            int count = bytes.Length;
            while (count >= 2 && bytes[count - 1] == 0 && bytes[count - 2] == 0) count -= 2;
            return Encoding.Unicode.GetString(bytes, 0, count);
        }
    }

    private static void WriteFString(BinaryWriter bw, string value)
    {
        if (string.IsNullOrEmpty(value))
        {
            bw.Write(0);
            return;
        }
        bool isAscii = true;
        for (int i = 0; i < value.Length; i++)
        {
            if (value[i] > 127) { isAscii = false; break; }
        }
        if (isAscii)
        {
            byte[] bytes = Encoding.ASCII.GetBytes(value);
            bw.Write(bytes.Length + 1);
            bw.Write(bytes);
            bw.Write((byte)0);
        }
        else
        {
            byte[] bytes = Encoding.Unicode.GetBytes(value);
            bw.Write(-(value.Length + 1));
            bw.Write(bytes);
            bw.Write((ushort)0);
        }
    }

    private static void WriteDotModFile(string srcRoot, string workshopModDir, string modsOutputDir, ulong modId, string modFilePath)
    {
        string modInfoPath = CombinePath(srcRoot, "mod.info");
        if (!FileExistsLong(modInfoPath))
            modInfoPath = CombinePath(workshopModDir, "mod.info");

        string modName = modId.ToString();
        List<string> maps = new List<string>();
        if (FileExistsLong(modInfoPath))
        {
            byte[] infoBytes = ReadAllBytesLong(modInfoPath);
            using (MemoryStream ms = new MemoryStream(infoBytes))
            using (BinaryReader br = new BinaryReader(ms))
            {
                string parsedName = ReadFString(br);
                if (!string.IsNullOrEmpty(parsedName)) modName = parsedName;
                if (ms.Position + 4 <= ms.Length)
                {
                    int mapCount = br.ReadInt32();
                    if (mapCount >= 0 && mapCount < 256)
                    {
                        for (int i = 0; i < mapCount; i++)
                        {
                            maps.Add(ReadFString(br));
                        }
                    }
                }
            }
        }

        string metaPath = CombinePath(srcRoot, "modmeta.info");
        if (!FileExistsLong(metaPath))
            metaPath = CombinePath(workshopModDir, "modmeta.info");

        byte[] metaBytes = null;
        byte modType = 1;
        if (FileExistsLong(metaPath))
        {
            metaBytes = ReadAllBytesLong(metaPath);
            try
            {
                using (MemoryStream ms = new MemoryStream(metaBytes))
                using (BinaryReader br = new BinaryReader(ms))
                {
                    if (ms.Position + 4 <= ms.Length)
                    {
                        int pairCount = br.ReadInt32();
                        if (pairCount >= 0 && pairCount < 512)
                        {
                            for (int i = 0; i < pairCount; i++)
                            {
                                string k = ReadFString(br);
                                string v = ReadFString(br);
                                if (string.Equals(k, "ModType", StringComparison.OrdinalIgnoreCase))
                                {
                                    byte parsedType;
                                    if (byte.TryParse(v.Trim(), out parsedType))
                                        modType = parsedType;
                                }
                            }
                        }
                    }
                }
            }
            catch
            {
                modType = 1;
            }
        }

        using (FileStream fs = OpenWriteLong(modFilePath))
        using (BinaryWriter bw = new BinaryWriter(fs))
        {
            bw.Write(modId);
            WriteFString(bw, modName);
            WriteFString(bw, "../../../ShooterGame/Content/Mods/" + modId.ToString());
            bw.Write(maps.Count);
            for (int i = 0; i < maps.Count; i++)
            {
                WriteFString(bw, maps[i]);
            }
            bw.Write((uint)0xFF22FF33U);
            bw.Write((uint)2U);
            bw.Write(modType);
            if (metaBytes != null && metaBytes.Length > 0)
                bw.Write(metaBytes);
            else
                bw.Write(0);
        }
    }

    public static ArkModExtractResult ExtractMod(string workshopModDir, string modsOutputDir, ulong modId)
    {
        return ExtractMod(workshopModDir, modsOutputDir, modId, true, null, 0, 1, 1, 55.0, 35.0);
    }

    public static ArkModExtractResult ExtractMod(string workshopModDir, string modsOutputDir, ulong modId, bool showProgress)
    {
        return ExtractMod(workshopModDir, modsOutputDir, modId, showProgress, null, 0, 1, 1, 55.0, 35.0);
    }

    private static void WriteProgressJsonSafe(string path, int callerPid, string stage, ulong modId, int modIndex, int totalMods, int percent, string detail, int filesDone, int totalFiles, double mbDone, double speedMBs)
    {
        if (string.IsNullOrEmpty(path)) return;
        try
        {
            string escDetail = (detail ?? string.Empty).Replace("\\", "\\\\").Replace("\"", "\\\"").Replace("\r", " ").Replace("\n", " ");
            string json = string.Format(
                System.Globalization.CultureInfo.InvariantCulture,
                "{{\"pid\":{0},\"stage\":\"{1}\",\"modId\":\"{2}\",\"modIndex\":{3},\"totalMods\":{4},\"percent\":{5},\"detail\":\"{6}\",\"filesDone\":{7},\"totalFiles\":{8},\"mbDone\":{9:F1},\"speedMBs\":{10:F1},\"updatedAt\":\"{11}\",\"error\":\"\"}}",
                callerPid, stage, modId, modIndex, totalMods, percent, escDetail, filesDone, totalFiles, mbDone, speedMBs, DateTime.UtcNow.ToString("o"));
            string tmp = path + ".tmp." + Guid.NewGuid().ToString("N").Substring(0, 6);
            File.WriteAllText(tmp, json, new UTF8Encoding(false));
            if (File.Exists(path))
            {
                try { File.Replace(tmp, path, null); return; }
                catch { File.Copy(tmp, path, true); File.Delete(tmp); return; }
            }
            File.Move(tmp, path);
        }
        catch { }
    }

    public static ArkModExtractResult ExtractMod(string workshopModDir, string modsOutputDir, ulong modId, bool showProgress, string progressFilePath, int callerPid, int modIndex, int totalMods, double basePct, double spanPct)
    {
        ArkModExtractResult res = new ArkModExtractResult();
        try
        {
            if (string.IsNullOrEmpty(workshopModDir) || !DirectoryExistsLong(workshopModDir))
            {
                res.Ok = false;
                res.Error = "Workshop mod directory not found: " + workshopModDir;
                return res;
            }

            string cleanWorkshopDir = StripLongPrefix(workshopModDir).TrimEnd('\\', '/');
            string cleanModsOut = StripLongPrefix(modsOutputDir).TrimEnd('\\', '/');
            string wneDir = CombinePath(cleanWorkshopDir, "WindowsNoEditor");
            string srcRoot = DirectoryExistsLong(wneDir) ? wneDir : cleanWorkshopDir;
            string targetDir = CombinePath(cleanModsOut, modId.ToString());
            string modFilePath = CombinePath(cleanModsOut, modId.ToString() + ".mod");

            ConcurrentDictionary<string, byte> knownDirs = new ConcurrentDictionary<string, byte>(StringComparer.OrdinalIgnoreCase);
            EnsureDirectoryLong(cleanModsOut, knownDirs);
            EnsureDirectoryLong(targetDir, knownDirs);

            List<string> allFiles = EnumerateFilesLong(srcRoot);
            List<string> workItems = new List<string>(allFiles.Count);
            for (int i = 0; i < allFiles.Count; i++)
            {
                string f = allFiles[i];
                if (f.EndsWith(".z.uncompressed_size", StringComparison.OrdinalIgnoreCase))
                    continue;
                workItems.Add(f);
            }

            if (workItems.Count == 0)
            {
                res.Ok = false;
                res.Error = "No extractable files found in: " + srcRoot;
                return res;
            }

            int extracted = 0;
            int copied = 0;
            int skipped = 0;
            int completed = 0;
            int totalFiles = workItems.Count;
            long totalBytes = 0;
            long liveBytes = 0;
            int timerDone = 0;
            Exception firstError = null;
            object errLock = new object();
            int dop = Math.Min(Math.Max(Environment.ProcessorCount, 2), 8);
            Stopwatch sw = Stopwatch.StartNew();
            Timer progressTimer = null;

            if (showProgress || !string.IsNullOrEmpty(progressFilePath))
            {
                if (!string.IsNullOrEmpty(progressFilePath))
                {
                    int initPct = (int)Math.Max(0, Math.Min(99, Math.Round(basePct)));
                    WriteProgressJsonSafe(progressFilePath, callerPid, "extracting", modId, modIndex, totalMods, initPct, string.Format("Extracting mod {0} (0/{1} files)...", modId, totalFiles), 0, totalFiles, 0.0, 0.0);
                }
                progressTimer = new Timer(_ =>
                {
                    if (Volatile.Read(ref timerDone) != 0) return;
                    try
                    {
                        int done = Volatile.Read(ref completed);
                        if (done >= totalFiles) return;
                        double pct = totalFiles > 0 ? (done * 100.0) / totalFiles : 0.0;
                        long written = Volatile.Read(ref liveBytes);
                        double mb = written / 1048576.0;
                        double sec = sw.Elapsed.TotalSeconds;
                        double mbps = sec > 0.1 ? mb / sec : 0.0;
                        string msg = string.Format(
                            "Extracting mod {0}: {1}/{2} files ({3:F0}%) - {4:F1} MB ({5:F1} MB/s)",
                            modId, done, totalFiles, pct, mb, mbps);
                        if (showProgress)
                        {
                            Console.WriteLine("[PROGRESS] " + msg + "...");
                        }
                        if (!string.IsNullOrEmpty(progressFilePath))
                        {
                            double overall = basePct + (spanPct * (pct / 100.0));
                            int overallInt = (int)Math.Max(0, Math.Min(99, Math.Round(overall)));
                            WriteProgressJsonSafe(progressFilePath, callerPid, "extracting", modId, modIndex, totalMods, overallInt, msg, done, totalFiles, mb, mbps);
                        }
                    }
                    catch { }
                }, null, 2500, 2500);
            }

            try
            {
                Parallel.ForEach(
                    workItems,
                    new ParallelOptions { MaxDegreeOfParallelism = dop },
                    (srcFile, loopState) =>
                    {
                        if (loopState.ShouldExitCurrentIteration) return;
                        try
                        {
                            string rel = srcFile.Substring(srcRoot.Length).TrimStart('\\', '/');
                            bool isZ = rel.EndsWith(".z", StringComparison.OrdinalIgnoreCase);
                            string dstRel = isZ ? rel.Substring(0, rel.Length - 2) : rel;
                            string dstFile = CombinePath(targetDir, dstRel);

                            long srcSize;
                            ulong srcWrite;
                            long dstSize;
                            ulong dstWrite;
                            if (GetFileInfoLong(srcFile, out srcSize, out srcWrite) &&
                                GetFileInfoLong(dstFile, out dstSize, out dstWrite) &&
                                dstWrite >= srcWrite)
                            {
                                bool canSkip = false;
                                if (isZ)
                                {
                                    long expectedUncomp;
                                    if (TryGetExpectedUncompressedSize(srcFile, out expectedUncomp) && dstSize == expectedUncomp)
                                        canSkip = true;
                                }
                                else if (dstSize == srcSize)
                                {
                                    canSkip = true;
                                }

                                if (canSkip)
                                {
                                    Interlocked.Increment(ref skipped);
                                    Interlocked.Add(ref totalBytes, dstSize);
                                    Interlocked.Increment(ref completed);
                                    return;
                                }
                            }

                            string dstParent = GetParentDir(dstFile);
                            EnsureDirectoryLong(dstParent, knownDirs);

                            long written;
                            if (isZ)
                            {
                                written = DecompressArkZFile(srcFile, dstFile, ref liveBytes);
                                Interlocked.Increment(ref extracted);
                            }
                            else
                            {
                                written = CopyFileLong(srcFile, dstFile, ref liveBytes);
                                Interlocked.Increment(ref copied);
                            }
                            Interlocked.Add(ref totalBytes, written);
                            Interlocked.Increment(ref completed);
                        }
                        catch (Exception ex)
                        {
                            lock (errLock)
                            {
                                if (firstError == null) firstError = ex;
                            }
                            loopState.Stop();
                        }
                    });
            }
            finally
            {
                Interlocked.Exchange(ref timerDone, 1);
                if (progressTimer != null) progressTimer.Dispose();
                sw.Stop();
            }

            if (firstError != null)
            {
                res.Ok = false;
                res.Error = firstError.Message;
                return res;
            }

            WriteDotModFile(srcRoot, cleanWorkshopDir, cleanModsOut, modId, modFilePath);

            res.Ok = true;
            res.ExtractedFiles = extracted;
            res.CopiedFiles = copied;
            res.SkippedFiles = skipped;
            res.TotalBytes = totalBytes;
            res.ModFilePath = modFilePath;
            return res;
        }
        catch (Exception ex)
        {
            res.Ok = false;
            res.Error = ex.Message;
            return res;
        }
    }
}
'@
}

function Invoke-ExtractArkMod {
    param(
        [Parameter(Mandatory = $true)][string]$WorkshopModDir,
        [Parameter(Mandatory = $true)][string]$ModsOutputDir,
        [Parameter(Mandatory = $true)][string]$ModId,
        [bool]$ShowProgress = $true,
        [string]$ProgressFilePath = "",
        [int]$CallerPid = 0,
        [int]$ModIndex = 1,
        [int]$TotalMods = 1,
        [double]$BasePct = 55.0,
        [double]$SpanPct = 35.0
    )
    if ([string]::IsNullOrWhiteSpace($ProgressFilePath)) {
        return [ArkLongPathModExtractor]::ExtractMod($WorkshopModDir, $ModsOutputDir, [uint64]$ModId, $ShowProgress)
    }
    return [ArkLongPathModExtractor]::ExtractMod($WorkshopModDir, $ModsOutputDir, [uint64]$ModId, $ShowProgress, $ProgressFilePath, $CallerPid, $ModIndex, $TotalMods, $BasePct, $SpanPct)
}
