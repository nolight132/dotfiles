{ lib, pkgs }:

let
  # JUCE 8 plugins draw through Direct2D on top of D3D11, and on Wine's own D3D11 their editors
  # freeze. DXVK replaces these D3D and DXGI libraries in a Wine prefix with its Vulkan build.
  dlls = [
    "d3d8"
    "d3d9"
    "d3d10core"
    "d3d11"
    "dxgi"
  ];
in
{
  inherit dlls;

  # Formats Wine registry DllOverrides entries for all DXVK libraries under the given load mode.
  dllOverrides = mode: lib.concatMapStrings (dll: "\"${dll}\"=\"${mode}\"\n") dlls;

  # Shell fragment for a Home Manager activation script that installs 64-bit and 32-bit DXVK DLLs
  # into an existing Wine prefix.
  installInto = prefix: ''
    for dll in ${lib.concatStringsSep " " dlls}; do
      run install -m644 "${pkgs.dxvk.bin}/x64/$dll.dll" "${prefix}/drive_c/windows/system32/$dll.dll"
      run install -m644 "${pkgs.dxvk.bin}/x32/$dll.dll" "${prefix}/drive_c/windows/syswow64/$dll.dll"
    done
  '';
}
