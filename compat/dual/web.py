"""Apply after compat/win7/prepare.py, in a throwaway copy of the client."""
from pathlib import Path
p=Path('lib/src/api.dart')
s=p.read_text()
out=s[:s.index("class PortalApi")].replace("import 'dart:io';","import 'dart:html' as html;\nimport 'dart:async';").replace("import 'package:flutter_secure_storage/flutter_secure_storage.dart';","")
out+="""
class WebSocket {
  WebSocket(this.ws);
  final html.WebSocket ws;
  StreamSubscription<dynamic> listen(void Function(dynamic) event,{Function? onError,void Function()? onDone,bool? cancelOnError}){
    final stream=StreamController<dynamic>();
    ws.onMessage.listen((m)=>stream.add(m.data));
    ws.onClose.listen((_){if(!stream.isClosed)stream.close();});
    ws.onError.listen((_){if(!stream.isClosed)stream.addError(const ApiException('Прекината врска'));});
    return stream.stream.listen(event,onError:onError,onDone:onDone,cancelOnError:cancelOnError);
  }
  Future<void> close() async {ws.close();}
}
class PortalApi {
  bool hasSession=false;
  int _generation=0;
  void dispose(){}
  Future<void> restoreSession() async {hasSession=(await get('/state'))['active']==true;}
  Future<void> login({required String username,required String password}) async {
    _generation++; hasSession=false;
    await post('/api/login',{'username':username,'password':password});
    await restoreSession();
    if(!hasSession) throw const ApiException('Нема важечка сесија.');
  }
  Future<html.HttpRequest> _request(String path,String method,{Object? data,bool binary=false}) async {
    final issued=_generation;
    final r=html.HttpRequest();
    r.open(method,'.'+path);
    r.timeout=60000;
    if(binary)r.responseType='arraybuffer';
    if(data is String) r.setRequestHeader('Content-Type','application/json');
    final done=Completer<void>();
    r.onLoadEnd.first.then((_)=>done.complete());
    r.send(data);
    await done.future.timeout(const Duration(seconds:65));
    final code=r.status??0;
    if(issued!=_generation)throw const ApiException('Сесијата е сменета.');
    if(code==401)hasSession=false;
    if(code<200||code>=300){
      String message=code==429?'Премногу обиди. Почекај.':'Неуспешно барање. Проверете ја врската.';
      if(code==403)message='Пристапот е одбиен. Проверете ги дозволите и врската со серверот.';
      if(!binary){try{message=jsonDecode(r.responseText!)['error']?.toString()??message;}catch(_){}}
      throw ApiException(message,statusCode:code);
    }
    return r;
  }
  Future<Map<String,dynamic>> _send(String path,{String method='GET',Map<String,Object?>? body})async{
    final res=await _request(path,method,data:body==null?null:jsonEncode(body));
    try {
      final value=jsonDecode(res.responseText?.isNotEmpty==true?res.responseText!:'{}');
      if(value is Map<String,dynamic>)return value;
    } on FormatException { /* use a localized message below */ }
    throw ApiException('Серверот врати невалиден одговор.',statusCode:res.status);
  }
  Future<Map<String,dynamic>> get(String path)=>_send(path);
  Future<Map<String,dynamic>> post(String path,Map<String,Object?> body)=>_send(path,method:'POST',body:body);
  Future<void> logout()async{
    _generation++;
    hasSession=false;
    try{await post('/api/logout',{});}on ApiException { /* the launcher clears the local session before sending */ }
  }
  Future<void> changePassword({required String oldPassword, required String newPassword})async{
    await post('/api/change-password',{'oldPassword':oldPassword,'newPassword':newPassword}); hasSession=false;
  }
  Future<WebSocket> _live(String path)async{
    if(!hasSession) throw const ApiException('Сесијата е истечена.');
    final socket=html.WebSocket(Uri.base.resolve('.'+path).replace(scheme:'ws').toString());
    try {await Future.any([socket.onOpen.first,socket.onError.first.then((_)=>throw const ApiException('Прекината врска'))]).timeout(const Duration(seconds:12));}catch(_){socket.close();rethrow;}
    return WebSocket(socket);
  }
  Future<WebSocket> connectChatLive()=>_live('/api/chat/live');
  Future<WebSocket> connectVisitsLive()=>_live('/api/visits/live');
  Future<void> uploadChatAttachment(String id, Uint8List bytes, String fileName, String? mimeType, String caption)async{
    if(bytes.isEmpty||bytes.length>10485760)throw const ApiException('Проверете ја големината на прилогот.');
    final data=html.FormData()..append('caption',caption)..appendBlob('file',html.Blob([bytes],mimeType??'application/octet-stream'),fileName);
    await _request('/api/chat/conversations/$id/attachments','POST',data:data);
  }
  Future<Uint8List> chatAttachment(String conversationId,String attachmentId)async{
    final r=await _request('/api/chat/conversations/$conversationId/attachments/$attachmentId','GET',binary:true);
    return Uint8List.view(r.response as ByteBuffer);
  }
"""
out+=s[s.index('  Future<Map<String, dynamic>> me()'):s.index('  Future<void> uploadChatAttachment')]
out+=s[s.index('  Future<String> serverDate()'):s.index('  Future<WebSocket> connectVisitsLive')]+'}\n'
p.write_text(out)
for name in ('main.dart','src/offline_import_page.dart'):
 p=Path('lib')/name
 s=p.read_text().replace("import 'dart:io';","import 'dart:html' as html;" if name=='main.dart' else '')
 s=s.replace('await File(file.path!).readAsBytes()', 'file.bytes!').replace('FilePicker.platform.pickFiles(', 'FilePicker.platform.pickFiles(withData:true, ')
 if name=='main.dart':
  s=s.replace("          IconButton(tooltip: 'Освежи податоци'", """          if(html.Notification.supported) IconButton(
            tooltip: 'Известувања',
            icon: const Icon(Icons.notifications_outlined),
            onPressed: () async {
              String text='Известувањата се прикажуваат во насловот на картичката.';
              try{
                final allowed=html.Notification.permission=='granted'||await html.Notification.requestPermission()=='granted';
                if(allowed)text='Известувањата се вклучени додека апликацијата е отворена.';
              }catch(_){}
              if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(text)));
            }),
          IconButton(tooltip: 'Освежи податоци'""")
  s=s.replace("const Text('Идризово'),","const Flexible(child:Text('Идризово',overflow:TextOverflow.ellipsis)),")
  s=s.replace("    try { await api.logout(); }", "    html.document.title='ZDNP · е-Поднесоци';\n    try { await api.logout(); }")
  s=s[:s.index('  final path = await file_picker.FilePicker.platform.saveFile(')]+"""
  final url=html.Url.createObjectUrlFromBlob(html.Blob([bytes],mimeType??'application/octet-stream'));
  html.AnchorElement(href:url)..download=fileName..click();
  Timer(const Duration(minutes:1),()=>html.Url.revokeObjectUrl(url));
  return fileName;
}
"""
  s=s.replace('!Platform.isWindows || ','').replace('Platform.isWindows && ','')
  s=s.replace("import 'src/api.dart';","import 'src/api.dart';\nimport 'package:flutter/services.dart' show rootBundle;")
  for weight,method in [('Regular','Regular'),('Bold','Bold')]:
   s=s.replace('await PdfGoogleFonts.notoSans'+method+'()', "pw.Font.ttf(await rootBundle.load('assets/Roboto-"+weight+".ttf'))")
 p.write_text(s)
p=Path('lib/src/windows_notifications.dart')
s=p.read_text().replace("import 'dart:io';","import 'dart:html' as html;")
s=s.replace("import 'package:flutter/services.dart';","").replace("  static const _channel = MethodChannel('zdnp/windows-background');","")
s=s.replace("import 'package:flutter_secure_storage/flutter_secure_storage.dart';","").replace('final _storage = const FlutterSecureStorage();','').replace('!Platform.isWindows || ','')
s=s.replace("int.tryParse(await _storage.read(key: _key) ?? '')","int.tryParse(html.window.sessionStorage[_key]??'')").replace('await _storage.write(key: _key, value: next.toString());','html.window.sessionStorage[_key]=next.toString();')
s=s.replace("final delivered = await _channel.invokeMethod<bool>('notify', summary);","html.document.title='ZDNP • $summary'; if(html.Notification.supported && html.Notification.permission=='granted' && html.document.hidden==true){try{html.Notification('ZDNP е-Поднесоци',body:summary,tag:'zdnp-events');}catch(_){}} const delivered=true;")
p.write_text(s)
p=Path('pubspec.yaml')
p.write_text(p.read_text().replace('  assets:\n','  assets:\n    - assets/Roboto-Regular.ttf\n    - assets/Roboto-Bold.ttf\n'))
Path('web').mkdir(exist_ok=True)
Path('web/index.html').write_text('''<!doctype html><html lang="mk"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>ZDNP · е-Поднесоци</title></head><body><script>window.addEventListener("flutter-first-frame",function(){window.zdnpReady=true;});setInterval(function(){fetch('./state',{cache:'no-store'}).catch(function(){document.body.textContent='Отворете ја апликацијата повторно преку кратенката ZDNP.';});},30000);</script><script src="main.dart.js"  defer></script></body></html>''')
p=Path("lib/main.dart");p.write_text(p.read_text().replace("e is HttpException","e is ApiException"))
