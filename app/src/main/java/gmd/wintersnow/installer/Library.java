package gmd.wintersnow.installer;

import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageInstaller;
import android.app.PendingIntent;
import android.content.ContentValues;
import android.os.Build;
import android.os.Environment;
import android.provider.MediaStore;
import android.content.SharedPreferences;
import android.net.Uri;
import android.provider.DocumentsContract;
import android.os.Handler;
import android.os.Looper;
import org.json.*;
import java.io.*;
import java.net.*;
import java.security.*;
import java.util.*;
import java.util.concurrent.*;
import javax.net.ssl.HttpsURLConnection;

final class Library {
    interface Listener { void changed(boolean catalog); }
    private final Context app;
    final SharedPreferences prefs;
    private static Library instance;
    static synchronized Library get(Context c) {
        if(instance==null)instance=new Library(c.getApplicationContext());
        return instance;
    }
    private final ExecutorService queue=Executors.newSingleThreadExecutor();
    private final Handler main=new Handler(Looper.getMainLooper());
    final Map<String,Item> entries=new LinkedHashMap<>();
    private volatile String token="";
    String account="";
    String accessInfo="";
    private final Set<String> linkedRepositories=new LinkedHashSet<>();
    volatile String status="";
    volatile boolean busy, downloading, cancelRequested;
    void cancelDownload(){if(downloading)cancelRequested=true;}
    Listener listener;

    private Library(Context c) {
        app=c;
        prefs=c.getSharedPreferences("library",Context.MODE_PRIVATE);
        try(InputStream f=c.getAssets().open("catalog.json")) {
            for(JSONObject j:list(new JSONArray(read(f)))) {
                Item a=new Item(j);
                if(Item.publicRepository(a.repo) && !a.mod())entries.put(a.key,a);
            }
            for(JSONObject j:list(new JSONArray(prefs.getString("personal","[]")))){Item a=new Item(j);entries.put(a.key,a);}
            JSONArray cachedPublic=new JSONArray();
            for(JSONObject j:list(new JSONArray(prefs.getString("catalog","[]")))){
                Item a=new Item(j);
                if(!Item.publicRepository(a.repo) || a.mod())continue;
                cachedPublic.put(j);
                Item old=entries.get(a.key);
                if((!a.key.equals("WinterInstaller")||newerInstaller(a.tag))&&(old==null || a.compareRelease(old)>=0))entries.put(a.key,a);
            }
            prefs.edit().putString("catalog",cachedPublic.toString()).apply();
        } catch(Exception e){status="Ошибка чтения каталога";}
        String pending=prefs.getString("partial",null);
        if(pending!=null)queue.execute(()->discard(Uri.parse(pending)));
    }
    static List<JSONObject> list(JSONArray a)throws JSONException {
        ArrayList<JSONObject> result=new ArrayList<>();
        for(int i=0;i<a.length();i++)result.add(a.getJSONObject(i));
        return result;
    }
    static String read(InputStream in)throws IOException {
        ByteArrayOutputStream out=new ByteArrayOutputStream();byte[] buf=new byte[8192];int count;
        while((count=in.read(buf))!=-1) {
            if(out.size()+count>12*1024*1024)throw new IOException("Слишком большой каталог");
            out.write(buf,0,count);
        }
        return out.toString("UTF-8");
    }
    boolean offline(Item a){return a.repo.equals("device");}
    void disconnect(){
        token="";account="";accessInfo="";linkedRepositories.clear();
        entries.values().removeIf(Item::isPrivate);
        status="GitHub отключён";
        changed(true);
    }
    void importApk(Uri uri,String title,String file){
        if(busy)return;
        busy=true;report("Проверяем APK…");
        queue.execute(()->{
            try{
                long size=0;MessageDigest digest=MessageDigest.getInstance("SHA-256");
                byte[] buffer=new byte[65536];int n;
                try(InputStream in=app.getContentResolver().openInputStream(uri)){
                    if(in==null)throw new IOException("Файл недоступен");
                    byte[] signature=new byte[4];new DataInputStream(in).readFully(signature);
                    if(signature[0]!=80||signature[1]!=75||signature[2]!=3||signature[3]!=4)throw new IOException("Неверный формат APK");
                    digest.update(signature);size=4;
                    while((n=in.read(buffer))!=-1){digest.update(buffer,0,n);size+=n;}
                }
                boolean manifest=false;
                try(java.util.zip.ZipInputStream apk=new java.util.zip.ZipInputStream(app.getContentResolver().openInputStream(uri))){
                    java.util.zip.ZipEntry entry;
                    while((entry=apk.getNextEntry())!=null){
                        if(entry.getName().equals("AndroidManifest.xml")){manifest=true;break;}
                    }
                }
                if(!manifest)throw new IOException("В APK отсутствует AndroidManifest.xml");
                StringBuilder hex=new StringBuilder();for(byte b:digest.digest())hex.append(String.format(Locale.ROOT,"%02x",b&255));
                JSONObject j=new JSONObject().put("key","device."+hex).put("title",title).put("repo","device").put("file",file)
                    .put("tag","С телефона").put("sha",hex.toString()).put("id",1).put("date","").put("size",size);
                Item a=new Item(j);JSONArray saved=new JSONArray();
                for(JSONObject old:list(new JSONArray(prefs.getString("personal","[]"))))if(!old.getString("key").equals(a.key))saved.put(old);
                saved.put(j);prefs.edit().putString("personal",saved.toString()).putString("uri."+a.key,uri.toString()).commit();
                main.post(()->{entries.put(a.key,a);busy=false;status="Добавлено: "+a.title;if(listener!=null)listener.changed(true);});
            }catch(Exception e){main.post(()->{busy=false;report("Не удалось добавить APK: "+e.getMessage());});}
        });
    }
    private void changed(boolean refresh){main.post(()->{if(listener!=null)listener.changed(refresh);});}
    private void report(String s){status=s;changed(false);}
    private static boolean allowed(URL u) {
        String h=u.getHost().toLowerCase(Locale.ROOT);
        return "https".equals(u.getProtocol()) && (u.getPort()==-1 || u.getPort()==443) && u.getUserInfo()==null &&
            (h.equals("api.github.com")||h.equals("github.com")||h.endsWith(".githubusercontent.com"));
    }
    static final class GitHubError extends IOException {
        final int code;
        GitHubError(int code,boolean limited){
            super(limited?"GitHub временно ограничил число запросов. Попробуй позже."
                :code==401?"GitHub отклонил токен. Проверь срок действия или создай новый."
                :code==404?"GitHub не нашёл репозиторий или токен не даёт к нему доступа."
                :code==403?"GitHub запретил запрос. Проверь выбранные репозитории и Contents: Read-only."
                :"Ответ GitHub "+code);
            this.code=code;
        }
    }
    private HttpsURLConnection connect(String path,String accept,String credential)throws IOException{
        URL u=new URL("https://api.github.com/"+path);
        for(int i=0;i<6 && allowed(u);i++){
            HttpsURLConnection c=(HttpsURLConnection)u.openConnection();
            c.setUseCaches(false);c.setInstanceFollowRedirects(false);c.setConnectTimeout(15000);c.setReadTimeout(30000);
            c.setRequestProperty("User-Agent","WinterInstaller/1.0");c.setRequestProperty("Accept",accept);
            if(u.getHost().equals("api.github.com")&&!credential.isEmpty())c.setRequestProperty("Authorization","Bearer "+credential);
            int code;
            try {code=c.getResponseCode();}catch(IOException e){c.disconnect();throw e;}
            if(code==200)return c;
            String location=c.getHeaderField("Location");
            boolean limited=code==429 || (code==403 && ("0".equals(c.getHeaderField("X-RateLimit-Remaining")) || c.getHeaderField("Retry-After")!=null));
            c.disconnect();
            if(code>=300&&code<400&&location!=null){u=new URL(u,location);continue;}
            throw new GitHubError(code,limited);
        }
        throw new IOException("Недоступный адрес загрузки");
    }

    private String fetchJson(String path,String credential)throws IOException {
        HttpsURLConnection c=connect(path,"application/vnd.github+json",credential);
        try(InputStream in=c.getInputStream()){return read(in);}
        finally{c.disconnect();}
    }
    private static String failure(Exception e){
        if(e instanceof GitHubError)return e.getMessage();
        if(e instanceof JSONException)return "GitHub вернул неожиданные данные.";
        if(e instanceof java.net.UnknownHostException||e instanceof java.net.SocketTimeoutException
            || e instanceof javax.net.ssl.SSLException)return "Нет соединения с GitHub. Проверь сеть и повтори.";
        return e.getMessage()==null?"Ошибка при обращении к GitHub.":e.getMessage();
    }
    void connectAccount(String candidate){
        if(busy||candidate.isEmpty())return;
        busy=true;report("Проверяем токен в GitHub…");
        queue.execute(()->{
            try{
                String login=PrivateCatalog.login(path->fetchJson(path,candidate));
                main.post(()->{token=candidate;account=login;busy=false;refresh();});
            }catch(Exception e){
                main.post(()->{busy=false;status=failure(e);changed(true);});
            }
        });
    }
    void addRepository(String input){
        if(busy||token.isEmpty())return;
        busy=true;report("Проверяем доступ к репозиторию…");
        queue.execute(()->{
            try{
                String name=PrivateCatalog.checkLink(path->fetchJson(path,token),input);
                main.post(()->{linkedRepositories.add(name);busy=false;refresh();});
            }catch(Exception e){
                main.post(()->{
                    busy=false;
                    if(e instanceof GitHubError && ((GitHubError)e).code==401)disconnect();
                    status=failure(e);changed(true);
                });
            }
        });
    }
    private static String keyFor(String repo,String tag,String file){
        if(Item.BLUELETT.equals(repo))return "Bluelett.ipa".equals(file) ? Item.BLUELETT : null;
        if(Item.INSTALLER.equals(repo)){
            return file.matches("WinterInstaller-[0-9.]+\\.apk")?"WinterInstaller":null;
        }
        // Installer updates always come from the public installer repository.
        if(file.toLowerCase(Locale.ROOT).startsWith("winterinstaller"))return null;
        if(!Item.publicRepository(repo) && file.endsWith(".geode"))return file.substring(0,file.length()-6);
        if(!file.endsWith(".apk")&&!file.endsWith(".ipa"))return null;
        String[] prefixes={"winterbrowser","wintert-","winter-launcher","winter-island","wintertube","localmind","signal","windowslauncher","liquidlauncher","aerokit","phonecasesimulator"};
        String[] names={"Winter Browser","WinterT","Winter Launcher","Winter Island","WinterTube","LocalMind","Сигнал","Windows Launcher","Liquid Launcher","AeroKit","Phone Case Simulator"};
        for(int i=0;i<prefixes.length;i++)if(file.toLowerCase(Locale.ROOT).startsWith(prefixes[i]))return names[i];
        return null;
    }
    private boolean newerInstaller(String tag){
        try{
            String prefix=tag.startsWith("winter-installer-v")?"winter-installer-v":"v";
            if(!tag.startsWith(prefix))return false;
            String[] next=tag.substring(prefix.length()).split("\\.");
            String[] current=app.getPackageManager().getPackageInfo(app.getPackageName(),0).versionName.split("\\.");
            for(int i=0;i<Math.max(next.length,current.length);i++){
                int a=i<next.length?Integer.parseInt(next[i]):0,b=i<current.length?Integer.parseInt(current[i]):0;
                if(a!=b)return a>b;
            }
        }catch(Exception ignored){}
        return false;
    }
    void refresh(){
        if(busy)return;busy=true;report("Проверяем релизы…");
        queue.execute(()->{
            Map<String,JSONObject> fresh=new HashMap<>();int ok=0;
            Set<String> repositories=new LinkedHashSet<>(Arrays.asList(Item.GAMES,Item.INSTALLER,Item.BLUELETT));
            String accessError="";
            boolean rejected=false;
            if(!token.isEmpty()){
                repositories.addAll(linkedRepositories);
                try{repositories.addAll(PrivateCatalog.discover(path->fetchJson(path,token)));}
                catch(Exception e){accessError=failure(e);rejected=e instanceof GitHubError && ((GitHubError)e).code==401;}
            }
            Set<String> loaded=new HashSet<>();
            for(String repo:repositories){
                try {
                    boolean isPublic=Item.publicRepository(repo);
                    if(!isPublic && rejected)continue;
                    JSONArray rels=new JSONArray(fetchJson("repos/"+Item.OWNER+"/"+repo+"/releases?per_page=100",isPublic?"":token));
                    for(JSONObject rel:list(rels)){
                        if(rel.optBoolean("draft"))continue;
                        String tag=rel.getString("tag_name"),date=rel.getString("published_at");
                        for(JSONObject a:list(rel.getJSONArray("assets"))){
                            String key=keyFor(repo,tag,a.getString("name"));
                            if("WinterInstaller".equals(key) && !newerInstaller(tag))continue;
                            JSONObject j=Item.release(repo,tag,date,a,key);
                            if(j==null)continue;
                            Item item=new Item(j);
                            JSONObject old=fresh.get(item.key);
                            if(old==null || item.compareRelease(new Item(old))>0)fresh.put(item.key,j);
                        }
                    }
                    loaded.add(repo);ok++;
                }catch(Exception e){
                    if(!Item.publicRepository(repo)){
                        accessError=repo+" · "+failure(e);
                        if(e instanceof GitHubError && ((GitHubError)e).code==401)rejected=true;
                    }else if(accessError.isEmpty())accessError=failure(e);
                }
            }
            final int count=ok, total=repositories.size();
            int readable=0;
            for(String repo:loaded)if(!Item.publicRepository(repo))readable++;
            final boolean expired=rejected;
            final String accessMessage;
            if(token.isEmpty())accessMessage=accessError;
            else if(rejected)accessMessage="GitHub отклонил токен. Подключи его заново.";
            else if(!accessError.isEmpty())accessMessage=accessError;
            else if(readable==0)accessMessage="@"+account+" · Закрытые репозитории не найдены. Проверь Repository access у токена или добавь ссылку в настройках GitHub приложения.";
            else accessMessage="@"+account+" · Доступно закрытых репозиториев: "+readable+".";
            main.post(()->{
                try{
                    if(expired)disconnect();
                    Map<String,JSONObject> cache=new HashMap<>();
                    for(JSONObject j:list(new JSONArray(prefs.getString("catalog","[]")))){
                        Item a=new Item(j);
                        if(Item.publicRepository(a.repo)&&!a.mod()&&!loaded.contains(a.repo))cache.put(a.key,j);
                    }
                    entries.values().removeIf(a->a.isPrivate() ||
                        (Item.publicRepository(a.repo) && loaded.contains(a.repo) && !fresh.containsKey(a.key)));
                    for(JSONObject j:fresh.values()){
                        Item a=new Item(j);if(expired&&a.isPrivate())continue;
                        Item old=entries.get(a.key);
                        if(old==null || a.compareRelease(old)>=0){entries.put(a.key,a);if(Item.publicRepository(a.repo) && !a.mod())cache.put(a.key,j);}
                    }
                    prefs.edit().putString("catalog",new JSONArray(cache.values()).toString()).apply();
                    accessInfo=token.isEmpty()?"":accessMessage;
                    status=accessMessage.isEmpty()?"Проверено репозиториев: "+count+" из "+total+".":accessMessage;
                }catch(JSONException e){status="Ошибка обновления каталога";}
                busy=false;if(listener!=null)listener.changed(true);
            });
        });
    }
    private Uri createOutput(Uri tree, String mime, String name) throws IOException {
        if(tree!=null){
            Uri parent=DocumentsContract.buildDocumentUriUsingTree(tree,DocumentsContract.getTreeDocumentId(tree));
            return DocumentsContract.createDocument(app.getContentResolver(),parent,mime,name);
        }
        if(Build.VERSION.SDK_INT<29)throw new IOException("Выбери папку для сохранения");
        ContentValues file=new ContentValues();
        file.put(MediaStore.MediaColumns.DISPLAY_NAME,name);
        file.put(MediaStore.MediaColumns.MIME_TYPE,mime);
        file.put(MediaStore.MediaColumns.RELATIVE_PATH,Environment.DIRECTORY_DOWNLOADS+"/");
        file.put(MediaStore.MediaColumns.IS_PENDING,1);
        return app.getContentResolver().insert(MediaStore.Downloads.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY),file);
    }
    private void discard(Uri u) {
        try{
            if(Build.VERSION.SDK_INT>=29 && MediaStore.AUTHORITY.equals(u.getAuthority())){
                app.getContentResolver().delete(u,MediaStore.MediaColumns.IS_PENDING+" = ?",new String[]{"1"});
            }else DocumentsContract.deleteDocument(app.getContentResolver(),u);
        }catch(Exception ignored){}
        prefs.edit().remove("partial").commit();
    }
    Uri saved(Item a){
        String stored=prefs.getString("saved."+a.sha,null);
        if(stored==null&&a.repo.equals("device"))stored=prefs.getString("uri."+a.key,null);
        if(stored==null)return null;
        return Uri.parse(stored);
    }
    void install(Item item, Uri uri) {
        if(busy)return;
        busy=true;
        report("Подготовка к установке · "+item.title);
        queue.execute(()->{
            PackageInstaller installer=app.getPackageManager().getPackageInstaller();
            int sessionId=-1;
            try {
                PackageInstaller.SessionParams params=new PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL);
                params.setSize(item.size);
                if(!item.packageId.isEmpty())params.setAppPackageName(item.packageId);
                if(Build.VERSION.SDK_INT>=31)params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_REQUIRED);
                sessionId=installer.createSession(params);
                try(PackageInstaller.Session session=installer.openSession(sessionId)){
                    MessageDigest hash=MessageDigest.getInstance("SHA-256");
                    long bytes=0;
                    try(InputStream input=app.getContentResolver().openInputStream(uri);
                        OutputStream output=session.openWrite("base.apk",0,item.size)){
                        if(input==null)throw new FileNotFoundException();
                        byte[] buffer=new byte[65536];
                        int n;
                        while((n=input.read(buffer))!=-1) {
                            bytes+=n;
                            if(bytes>item.size)throw new IOException("Неверный размер APK");
                            hash.update(buffer,0,n);
                            output.write(buffer,0,n);
                        }
                        session.fsync(output);
                    }
                    StringBuilder hex=new StringBuilder();
                    for(byte b:hash.digest())hex.append(String.format(Locale.ROOT,"%02x",b&255));
                    if(bytes!=item.size || !item.sha.contentEquals(hex))throw new IOException("Файл APK изменился. Скачай его снова.");
                    Intent result=new Intent(app,InstallResultReceiver.class).setAction(InstallResultReceiver.RESULT);
                    int flags=PendingIntent.FLAG_UPDATE_CURRENT;
                    if(Build.VERSION.SDK_INT>=31)flags|=PendingIntent.FLAG_MUTABLE;
                    session.commit(PendingIntent.getBroadcast(app,sessionId,result,flags).getIntentSender());
                }
            }catch(Exception e){
                if(sessionId!=-1)try{installer.abandonSession(sessionId);}catch(RuntimeException ignored){}
                main.post(()->{busy=false;report("Не удалось установить: "+failure(e));});
            }
        });
    }
    Intent confirmation;
    void installationResult(Intent intent){
        int result=intent.getIntExtra(PackageInstaller.EXTRA_STATUS,PackageInstaller.STATUS_FAILURE);
        busy=false;
        if(result==PackageInstaller.STATUS_PENDING_USER_ACTION){
            confirmation=intent.getParcelableExtra(Intent.EXTRA_INTENT);
            status="Подтверди установку в Android.";
        }else{
            confirmation=null;
            status=result==PackageInstaller.STATUS_SUCCESS?"Установлено.":
                result==PackageInstaller.STATUS_FAILURE_ABORTED?"Установка отменена.":
                result==PackageInstaller.STATUS_FAILURE_CONFLICT?"Android отклонил обновление из-за конфликта с установленным приложением.":
                "Android отклонил установку: "+intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE);
        }
        changed(true);
    }
    void download(List<Item> items,Uri tree){
        if(busy||items.isEmpty())return;
        busy=true;downloading=true;cancelRequested=false;report("Подготовка файлов…");changed(true);
        queue.execute(()->{
            int done=0,failed=0;String last="";
            for(Item a:items){
                if(cancelRequested)break;
                String heading=(done+failed+1)+"/"+items.size()+" · "+a.file;
                report(heading);
                Uri output=null;HttpsURLConnection conn=null;
                try {
                    String mime=a.file.endsWith(".apk")?"application/vnd.android.package-archive":"application/octet-stream";
                    if(a.isPrivate()&&token.isEmpty())throw new IOException("Подключи аккаунт с доступом к релизу");
                    if(!offline(a))conn=connect("repos/"+Item.OWNER+"/"+a.repo+"/releases/assets/"+a.id,"application/octet-stream",a.isPrivate()?token:"");
                    try(InputStream in=a.repo.equals("device")?app.getContentResolver().openInputStream(Uri.parse(prefs.getString("uri."+a.key,""))):conn.getInputStream()){
                        if(in==null)throw new IOException("Исходный файл недоступен");
                        output=createOutput(tree,mime,a.file);
                        if(output==null)throw new IOException("Папка недоступна");
                        prefs.edit().putString("partial",output.toString()).commit();
                        MessageDigest digest=MessageDigest.getInstance("SHA-256");long n=0,lastUpdate=0;byte[] buf=new byte[65536];
                        try(OutputStream out=app.getContentResolver().openOutputStream(output,"w")){
                            if(out==null)throw new IOException("Не удалось открыть файл");
                            int part;
                            while((part=in.read(buf))!=-1){
                                if(cancelRequested)throw new InterruptedIOException("Остановлено");
                                n+=part;if(n>a.size)throw new IOException("Неверный размер");
                                out.write(buf,0,part);digest.update(buf,0,part);
                                long now=android.os.SystemClock.elapsedRealtime();
                                if(now-lastUpdate>300){report(heading+" · "+(100*n/a.size)+"%");lastUpdate=now;}
                            }
                        }
                        StringBuilder hex=new StringBuilder();for(byte b:digest.digest())hex.append(String.format(Locale.ROOT,"%02x",b&255));
                        if(n!=a.size||!a.sha.contentEquals(hex))throw new IOException("Файл не прошёл проверку SHA-256");
                        if(cancelRequested)throw new InterruptedIOException("Остановлено");
                        if(tree==null && Build.VERSION.SDK_INT>=29){
                            ContentValues ready=new ContentValues();
                            ready.put(MediaStore.MediaColumns.IS_PENDING,0);
                            if(app.getContentResolver().update(output,ready,null,null)!=1)
                                throw new IOException("Не удалось сохранить файл в «Загрузки»");
                        }
                        prefs.edit().remove("partial").putString("saved."+a.sha,output.toString()).commit();
                        output=null;done++;
                    }
                }catch(Exception e){failed++;last=e.getMessage()==null?"Ошибка записи":e.getMessage();}
                finally{if(conn!=null)conn.disconnect();if(output!=null)discard(output);}
            }
            String summary=(cancelRequested?"Остановлено. ":"")+(tree==null?"Сохранено в «Загрузки»: ":"Сохранено: ")+done+(failed>0&&!cancelRequested?". Ошибок: "+failed+". "+last:".");
            main.post(()->{downloading=false;busy=false;status=summary;if(listener!=null)listener.changed(true);});
        });
    }
}
