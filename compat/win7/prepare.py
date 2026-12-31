"""Run only in a disposable checkout, from apps/e-podnesoci."""
from pathlib import Path
import re

spec = Path("pubspec.yaml")
s = spec.read_text(encoding="utf8")
assert "version: 0.3.3+10" in s
s = s.replace(">=3.13.0", ">=3.2.0")
for name, version in dict(flutter_secure_storage="9.2.2",file_picker="6.1.1",
    cryptography="2.7.0",crypto="3.0.3",pdf="3.10.8",printing="5.12.0",
    flutter_launcher_icons="0.13.1",flutter_lints="3.0.1").items():
    s = re.sub(rf"^  {name}: .*",f"  {name}: {version}",s,flags=re.M)
s = re.sub(r"^  (material_ui|cupertino_ui): .*\n","",s,flags=re.M)
spec.write_text(s,encoding="utf8")
for folder in ("lib","test"):
    for path in Path(folder).rglob("*.dart"):
        s = path.read_text(encoding="utf8")
        for a,b in [("material_ui/material_ui","flutter/material"),("cupertino_ui/cupertino_ui","flutter/cupertino"),
                    ("initialValue:", "value:"),(".withValues(alpha:", ".withOpacity("),
                    ("surfaceContainerHighest","surfaceVariant"),("FilePicker.pickFiles","FilePicker.platform.pickFiles"),
                    ("file_picker.FilePicker.saveFile","saveWindowsFile")]:
            s = s.replace(a,b)
        if "FilePicker.platform.pickFiles" in s:
            s = s.replace("final files = await file_picker.FilePicker.platform.pickFiles(", "final result = await file_picker.FilePicker.platform.pickFiles(")
            s = s.replace("if (files.isEmpty)", "if (result == null || result.files.isEmpty)").replace("final file = files.single;", "final file = result.files.single;")
            s = s.replace("if (!mounted || files.isEmpty)", "if (!mounted || result == null || result.files.isEmpty)").replace("selectedFiles = files;", "selectedFiles = result.files;")
            s = s.replace("allowedExtensions: const ['zdnp']", "allowMultiple: true, allowedExtensions: const ['zdnp']")
            s = s.replace("await file.readAsBytes()", "await File(file.path!).readAsBytes()")
            if "import 'dart:io';" not in s:
                s = "import 'dart:io';\n" + s
        s = s.replace("Избрани: ${files.length}", "Избрани: ${result.files.length}")
        s = s.replace("GlobalMaterialLocalizations.delegate", "flutter_localizations.GlobalMaterialLocalizations.delegate")
        if path == Path("lib/main.dart"):
            s += """
Future<String?> saveWindowsFile({required String fileName, required Uint8List bytes,
    String? mimeType, String? dialogTitle}) async {
  final path = await file_picker.FilePicker.platform.saveFile(
    dialogTitle: dialogTitle, fileName: fileName);
  if (path == null) return null;
  await File(path).writeAsBytes(bytes, flush: true);
  return path;
}
"""
        path.write_text(s,encoding="utf8")
installer = Path("installer.iss")
s = installer.read_text(encoding="utf8").replace("[Setup]", "[Setup]\\nMinVersion=6.1sp1".replace("\\n","\n"))
s = s.replace("ZDNP-ePodnesoci-Setup-x64","ZDNP-ePodnesoci-0.3.3-Win7-SP1-x64")
installer.write_text(s,encoding="utf-8-sig")
