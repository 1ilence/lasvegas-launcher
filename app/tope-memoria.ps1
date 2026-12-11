# Tope de memoria para el emulador: mete este proceso (y todo lo que abra después) en un Job de Windows
# con un límite de memoria comprometida. Si el emulador se pasa (VODKA, al armar shaders, puede pedir
# memoria sin parar), se cierra solo el emulador en vez de llenar la memoria y congelar toda la PC.
# Tope: 3/4 de la RAM, y siempre 8 GB por debajo del límite de Windows (RAM + archivo de paginación). Mínimo 12 GB.
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class TopeMemoria {
  [StructLayout(LayoutKind.Sequential)] struct Basica { public long a; public long b; public uint Flags; public UIntPtr MinWs; public UIntPtr MaxWs; public uint Procesos; public UIntPtr Afinidad; public uint Prioridad; public uint Clase; }
  [StructLayout(LayoutKind.Sequential)] struct Io { public ulong a, b, c, d, e, f; }
  [StructLayout(LayoutKind.Sequential)] struct Extendida { public Basica B; public Io I; public UIntPtr PorProceso; public UIntPtr PorJob; public UIntPtr PicoProceso; public UIntPtr PicoJob; }
  [StructLayout(LayoutKind.Sequential)] public class Estado { public uint Largo = 64; public uint Carga; public ulong Fisica; public ulong FisicaLibre; public ulong Comprometible; public ulong ComprometibleLibre; public ulong Virtual; public ulong VirtualLibre; public ulong Extra; }
  [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern IntPtr CreateJobObject(IntPtr a, string n);
  [DllImport("kernel32.dll")] static extern bool SetInformationJobObject(IntPtr j, int c, ref Extendida i, uint l);
  [DllImport("kernel32.dll")] static extern bool AssignProcessToJobObject(IntPtr j, IntPtr p);
  [DllImport("kernel32.dll")] static extern IntPtr GetCurrentProcess();
  [DllImport("kernel32.dll")] public static extern bool GlobalMemoryStatusEx([In, Out] Estado e);
  public static ulong Calcular() {
    var e = new Estado(); if (!GlobalMemoryStatusEx(e)) return 0;
    ulong gb = 1UL << 30, tope = e.Fisica / 4 * 3;
    if (e.Comprometible > 8 * gb && tope > e.Comprometible - 8 * gb) tope = e.Comprometible - 8 * gb;
    if (tope < 12 * gb) tope = 12 * gb;
    return tope;
  }
  public static bool Poner(ulong bytes) {
    IntPtr j = CreateJobObject(IntPtr.Zero, null); if (j == IntPtr.Zero) return false;
    var x = new Extendida(); x.B.Flags = 0x200; x.PorJob = (UIntPtr)bytes;   // JOB_OBJECT_LIMIT_JOB_MEMORY
    if (!SetInformationJobObject(j, 9, ref x, (uint)Marshal.SizeOf(typeof(Extendida)))) return false;
    return AssignProcessToJobObject(j, GetCurrentProcess());
  }
}
'@
function Poner-Tope {
  $b = [TopeMemoria]::Calcular()
  if ($b -and [TopeMemoria]::Poner($b)) { "Tope de memoria: {0:N0} GB (si se pasa, se cierra solo el emulador, no la PC)" -f ($b / 1GB) }
  else { 'No pude poner el tope de memoria.' }
}
