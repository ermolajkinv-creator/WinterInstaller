package gmd.wintersnow.installer;

import android.app.*;
import android.content.*;
import android.content.res.Configuration;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.net.Uri;
import android.provider.Settings;
import android.provider.DocumentsContract;
import android.os.*;
import android.text.*;
import android.view.*;
import android.widget.*;
import java.util.*;

public final class LibraryActivity extends Activity implements Library.Listener {
    private Library lib;
    private LinearLayout root,rows;
    private TextView progress,sectionTitle,stop;
    private EditText search;
    private boolean mods,dark;
    private String query="";
    private ArrayList<String> selection=new ArrayList<>();
    private int bg,surface,ink,muted,accent,onAccent,soft,style;
    private static final String[] STYLES={"Material You","Liquid Glass","Fluent"};
    private static final int FOLDER=51, IMPORT=52, ACCESS_FOR_DOWNLOAD=53, INSTALL_ACCESS=54;
    private String pendingInstallKey;
    @Override public void onCreate(Bundle state){
        super.onCreate(state);lib=Library.get(this);
        if(state!=null){pendingInstallKey=state.getString("installKey");mods=state.getBoolean("mods");query=state.getString("query","");selection=state.getStringArrayList("pending");if(selection==null)selection=new ArrayList<>();}
        build();
    }
    @Override protected void onStart(){super.onStart();lib.listener=this;changed(true);}
    @Override protected void onResume(){super.onResume();if(rows!=null)drawRows();}
    @Override protected void onStop(){if(lib.listener==this)lib.listener=null;super.onStop();}
    @Override protected void onSaveInstanceState(Bundle b){super.onSaveInstanceState(b);b.putBoolean("mods",mods);b.putString("query",query);b.putStringArrayList("pending",selection);b.putString("installKey",pendingInstallKey);}
    private int dp(float v){return Math.round(v*getResources().getDisplayMetrics().density);}
    private void pad(View v,int x,int y){v.setPadding(dp(x),dp(y),dp(x),dp(y));}
    private GradientDrawable shape(int color,int r){GradientDrawable s=new GradientDrawable();s.setColor(color);s.setCornerRadius(dp(style==2?Math.min(r,8):r));
        if(style==1&&(color==surface||color==soft)){
            s.setColors(new int[]{dark?0xff314c60:0xfff9fdff,color});
            s.setOrientation(GradientDrawable.Orientation.TL_BR);
            s.setStroke(dp(1),dark?0xff4a6678:0xffc7dae7);
        }
        return s;}
    private TextView label(String t,int size,int color,boolean bold){
        TextView v=new TextView(this);v.setText(t);v.setTextColor(color);v.setTextSize(size);
        if(bold)v.setTypeface(Typeface.create("sans-serif-medium",Typeface.NORMAL));
        return v;
    }
    private TextView action(String title,int fill,int color,Runnable click){
        TextView b=label(title,14,color,true);b.setGravity(Gravity.CENTER);b.setMinHeight(dp(44));pad(b,13,5);
        b.setBackground(new android.graphics.drawable.RippleDrawable(android.content.res.ColorStateList.valueOf(0x28888888),shape(fill,24),null));
        b.setFocusable(true);b.setOnClickListener(v->click.run());return b;
    }
    private LinearLayout vertical(){LinearLayout l=new LinearLayout(this);l.setOrientation(LinearLayout.VERTICAL);return l;}
    private LinearLayout bar(){LinearLayout l=new LinearLayout(this);l.setGravity(Gravity.CENTER_VERTICAL);return l;}
    private void flex(LinearLayout l,View v){l.addView(v,new LinearLayout.LayoutParams(0,-2,1));}
    private void space(LinearLayout l,int n){View v=new View(this);l.addView(v,dp(n),dp(n));}
    private void build(){
        int mode=lib.prefs.getInt("theme",0);
        dark=mode==2 || mode==0 && (getResources().getConfiguration().uiMode&Configuration.UI_MODE_NIGHT_MASK)==Configuration.UI_MODE_NIGHT_YES;
        bg=dark?0xff0f1721:0xfff4f8fc;surface=dark?0xff1a2735:0xffffffff;ink=dark?0xffe6f1fa:0xff12283b;
        muted=dark?0xffa8bbcb:0xff475f71;accent=dark?0xffa4deef:0xff125c78;onAccent=dark?0xff083342:0xffffffff;soft=dark?0xff263c4b:0xffddecf3;
        style=lib.prefs.getInt("style",0);
        if(style==0&&Build.VERSION.SDK_INT>=31){
            accent=getColor(dark?android.R.color.system_accent1_200:android.R.color.system_accent1_700);
            onAccent=getColor(dark?android.R.color.system_accent1_900:android.R.color.system_accent1_0);
            soft=getColor(dark?android.R.color.system_accent2_800:android.R.color.system_accent2_100);
        }else if(style==2){
            accent=dark?0xff8bcaff:0xff0067aa;soft=dark?0xff293a47:0xffdeedf8;
        }
        getWindow().getDecorView().setSystemUiVisibility(dark?0:View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR|View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR);
        getWindow().setStatusBarColor(bg);getWindow().setNavigationBarColor(bg);
        getWindow().setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE|WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_HIDDEN);
        root=vertical();root.setBackgroundColor(bg);root.setFocusableInTouchMode(true);setContentView(root);
        root.setOnApplyWindowInsetsListener((v,i)->{root.setPadding(dp(16)+i.getSystemWindowInsetLeft(),i.getSystemWindowInsetTop()+dp(8),dp(16)+i.getSystemWindowInsetRight(),i.getSystemWindowInsetBottom());return i.consumeSystemWindowInsets();});
        LinearLayout head=bar();root.addView(head);flex(head,label("WinterInstaller",28,ink,true));head.addView(action("Настройки",soft,ink,this::settings));
        space(root,10);LinearLayout tabs=bar();root.addView(tabs);
        flex(tabs,action("Приложения",mods?soft:accent,mods?ink:onAccent,()->tab(false)));
        space(tabs,8);flex(tabs,action("Моды Geode",mods?accent:soft,mods?onAccent:ink,()->tab(true)));
        space(root,10);search=new EditText(this);search.setSingleLine(true);search.setTextSize(15);search.setTextColor(ink);search.setHintTextColor(muted);
        search.setHint("Название, версия или формат");search.setBackground(shape(surface,18));pad(search,16,9);search.setText(query);root.addView(search);
        search.addTextChangedListener(new TextWatcher(){
            public void beforeTextChanged(CharSequence s,int start,int count,int after){}
            public void afterTextChanged(Editable s){}
            public void onTextChanged(CharSequence s,int start,int before,int count){query=s.toString();drawRows();}
        });
        LinearLayout actions=bar();root.addView(actions);sectionTitle=label("",15,muted,true);flex(actions,sectionTitle);
        TextView refresh=action("↻",bg,accent,()->{if(!lib.busy)lib.refresh();else say("Дождись завершения текущей операции");});
        refresh.setTextSize(22);refresh.setContentDescription("Обновить каталог");actions.addView(refresh,dp(48),dp(48));
        actions.addView(action("Скачать список",bg,accent,()->pick(visible())));
        ScrollView scroll=new ScrollView(this);root.addView(scroll,new LinearLayout.LayoutParams(-1,0,1));
        rows=vertical();scroll.addView(rows);progress=label("",13,muted,false);pad(progress,6,6);LinearLayout footer=bar();root.addView(footer);flex(footer,progress);stop=action("Стоп",soft,ink,()->lib.cancelDownload());footer.addView(stop);
        root.requestFocus();changed(true);
    }
    private void tab(boolean m){if(m==mods)return;mods=m;query="";build();}
    private List<Item> visible(){
        ArrayList<Item> result=new ArrayList<>();String q=query.trim().toLowerCase(Locale.ROOT);
        String[] terms=q.split("\\s+");
        for(Item item:lib.entries.values()){
            if(item.mod()!=mods)continue;
            String descriptor=(display(item)+" "+item.file+" "+item.shortVersion()+" "+item.kind()).toLowerCase(Locale.ROOT);
            boolean match=true;
            for(String term:terms)if(!descriptor.contains(term)){match=false;break;}
            if(match)result.add(item);
        }
        result.sort((a,b)->display(a).compareToIgnoreCase(display(b)));
        return result;
    }
    private String display(Item a){
        if(!a.mod())return a.title;
        String id=a.key;
        String t=id.substring(id.indexOf('.')+1).replace('-',' ');StringBuilder name=new StringBuilder();boolean upper=true;
        for(char c:t.toCharArray()){name.append(upper?Character.toUpperCase(c):c);upper=c==' ';}return name.toString();
    }
    private void drawRows(){
        if(rows==null)return;rows.removeAllViews();List<Item> items=visible();sectionTitle.setText((mods?"Моды":"Приложения")+" · "+items.size());
        for(Item a:items){
            LinearLayout card=bar();card.setBackground(shape(surface,18));pad(card,12,8);rows.addView(card);space(rows,5);
            String icon=a.mod()?"GD":a.kind().equals("IPA")?"iOS":"↓";
            TextView mark=label(icon,16,accent,true);mark.setGravity(Gravity.CENTER);mark.setBackground(shape(soft,12));card.addView(mark,dp(40),dp(40));space(card,12);
            LinearLayout info=vertical();flex(card,info);info.addView(label(display(a),17,ink,true));
            info.addView(label((a.versionName.isEmpty()?"":a.versionName+" · ")+a.kind()+" · "+android.text.format.Formatter.formatShortFileSize(this,a.size)+(lib.offline(a)?" · Офлайн":""),13,muted,false));
            if(a.kind().equals("APK")){
                long installed=installedVersion(a);
                Uri saved=lib.saved(a);
                String caption;
                Runnable perform;
                if(installed>0 && installed>=a.versionCode && getPackageManager().getLaunchIntentForPackage(a.packageId)!=null){
                    caption="Открыть";
                    perform=()->{
                        Intent launch=getPackageManager().getLaunchIntentForPackage(a.packageId);
                        if(launch!=null)startActivity(launch);else drawRows();
                    };
                }else if(saved!=null){
                    caption="Установить";
                    perform=()->install(a,saved);
                }else{
                    caption=installed>0 && installed<a.versionCode?"Обновить":"Скачать";
                    perform=()->pick(Collections.singletonList(a));
                }
                TextView button=action(caption,soft,accent,perform);
                button.setContentDescription(caption+" · "+display(a));
                card.addView(button);
            }
            if(!a.kind().equals("APK")){
                TextView more=action("›",surface,accent,()->details(a));more.setTextSize(24);more.setContentDescription("Открыть "+display(a));card.addView(more);
            }
            card.setOnClickListener(v->details(a));
        }
        if(!mods && query.trim().isEmpty() && lib.account.isEmpty())
            rows.addView(action("Подключить закрытые приложения",soft,ink,this::auth));
        if(items.isEmpty()){
            boolean searching=!query.trim().isEmpty();
            boolean locked=mods && !searching && lib.account.isEmpty();
            String message=locked?"Для просмотра модов подключи GitHub с доступом к репозиторию.":"Ничего не найдено";
            TextView empty=label(message,16,muted,false);pad(empty,8,24);rows.addView(empty);
            if(searching)rows.addView(action("Сбросить поиск",soft,ink,()->search.setText("")));
            else if(locked)rows.addView(action("Подключить GitHub",soft,ink,this::auth));
            else if(mods&&query.isEmpty())rows.addView(action("Проверить доступ GitHub",soft,ink,this::githubAccess));
        }
    }
    private long installedVersion(Item item){
        if(item.packageId.isEmpty())return 0;
        try{return getPackageManager().getPackageInfo(item.packageId,0).getLongVersionCode();}
        catch(android.content.pm.PackageManager.NameNotFoundException e){return 0;}
    }
    private void install(Item item,Uri uri){
        try(android.os.ParcelFileDescriptor file=getContentResolver().openFileDescriptor(uri,"r")){
            if(file==null)throw new java.io.FileNotFoundException();
        }catch(Exception e){
            lib.prefs.edit().remove("saved."+item.sha).apply();
            drawRows();
            if(lib.offline(item))say("Выбери исходный APK заново в настройках");
            else pick(Collections.singletonList(item));
            return;
        }
        if(lib.busy){say("Дождись завершения текущей операции");return;}
        if(!getPackageManager().canRequestPackageInstalls()){
            pendingInstallKey=item.key;
            try{startActivityForResult(new Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:"+getPackageName())),INSTALL_ACCESS);}
            catch(ActivityNotFoundException e){pendingInstallKey=null;say("Разреши установку из WinterInstaller в настройках Android");}
            return;
        }
        lib.install(item,uri);
    }
    private AlertDialog.Builder dialog(){return new AlertDialog.Builder(this,dark?android.R.style.Theme_Material_Dialog_Alert:android.R.style.Theme_Material_Light_Dialog_Alert);}
    private void details(Item a){
        ArrayList<String> actions=new ArrayList<>();actions.add(lib.offline(a)?"Сохранить копию":"Скачать файл");Uri saved=lib.saved(a);
        if(Build.VERSION.SDK_INT>=29 && a.kind().equals("APK"))actions.add("Сохранить в другую папку");
        if(saved!=null&&a.kind().equals("APK"))actions.add("Установить APK");
        if(!a.repo.equals("device"))actions.add("Релиз на GitHub");
        dialog().setTitle(display(a)).setItems(actions.toArray(new String[0]),(d,n)->{
            if(n==0){pick(Collections.singletonList(a));return;}
            if(actions.get(n).equals("Сохранить в другую папку")){pick(Collections.singletonList(a),true);return;}
            if(actions.get(n).equals("Установить APK")){
                install(a,saved);
            }else{
                try{startActivity(new Intent(Intent.ACTION_VIEW,Uri.parse(a.url())));}catch(Exception e){say("Браузер недоступен");}
            }
        }).setNeutralButton(a.shortVersion(),null).show();
    }
    private void settings(){
        String theme=new String[]{"Как в системе","Светлая","Тёмная"}[lib.prefs.getInt("theme",0)];
        String access=lib.account.isEmpty()?"Подключить GitHub":"GitHub · @"+lib.account;
        ArrayList<String> options=new ArrayList<>(Arrays.asList("Тема · "+theme,"Обновить каталог",access,"Добавить APK с телефона","Стиль · "+STYLES[style]));
        if(Build.VERSION.SDK_INT>=30)
            options.add("Доступ ко всем файлам · "+(Environment.isExternalStorageManager()?"включён":"выключен"));
        dialog().setTitle("Настройки").setItems(options.toArray(new String[0]),(d,n)->{
            if(n==5 && !openFileAccessSettings(false))say("Настройка доступа недоступна на этом устройстве");
            if(n==4)dialog().setTitle("Стиль").setSingleChoiceItems(STYLES,style,(w,i)->{lib.prefs.edit().putInt("style",i).apply();w.dismiss();build();}).show();
            if(n==3){if(lib.busy){say("Дождись завершения текущей операции");return;}startActivityForResult(startInLastFolder(new Intent(Intent.ACTION_OPEN_DOCUMENT).setType("*/*").addCategory(Intent.CATEGORY_OPENABLE).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION|Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)),IMPORT);}
            if(n==0)dialog().setTitle("Тема").setSingleChoiceItems(new String[]{"Как в системе","Светлая","Тёмная"},lib.prefs.getInt("theme",0),(w,i)->{lib.prefs.edit().putInt("theme",i).apply();w.dismiss();build();}).show();
            if(n==1){if(lib.busy)say("Дождись завершения текущей операции");else lib.refresh();}
            if(n==2){if(lib.busy)say("Дождись завершения текущей операции");else if(!lib.account.isEmpty())githubAccess();else auth();}
        }).show();
    }
    private void githubAccess(){
        if(lib.busy){say("Дождись завершения текущей операции");return;}
        dialog().setTitle("GitHub · @"+lib.account)
            .setMessage(lib.accessInfo+"\n\nВ настройках токена выбери нужные репозитории и выдай Contents: Read-only.")
            .setPositiveButton("Добавить по ссылке",(d,i)->repositoryDialog())
            .setNeutralButton("Настроить токен",(d,i)->tokenSettings())
            .setNegativeButton("Отключить",(d,i)->lib.disconnect()).show();
    }
    private void tokenSettings(){
        try{
            startActivity(new Intent(Intent.ACTION_VIEW,Uri.parse("https://github.com/settings/personal-access-tokens")));
        }catch(ActivityNotFoundException e){say("Браузер недоступен");}
    }
    private void repositoryDialog(){
        EditText link=new EditText(this);
        link.setSingleLine(true);link.setHint("Ссылка или название репозитория");
        link.setInputType(android.text.InputType.TYPE_CLASS_TEXT|android.text.InputType.TYPE_TEXT_VARIATION_URI);
        dialog().setTitle("Добавить репозиторий").setView(link)
            .setMessage("Вставь ссылку на закрытый репозиторий аккаунта "+Item.OWNER+". GitHub проверит доступ токена.")
            .setPositiveButton("Проверить",(d,i)->lib.addRepository(link.getText().toString()))
            .setNegativeButton("Отмена",null).show();
    }
    private void auth(){
        if(lib.busy){say("Дождись завершения текущей операции");return;}
        EditText token=new EditText(this);token.setSingleLine(true);token.setHint("Fine-grained token");token.setInputType(129);
        token.setImportantForAutofill(View.IMPORTANT_FOR_AUTOFILL_NO);
        AlertDialog d=dialog().setTitle("Доступ к закрытым релизам").setMessage("В настройках fine-grained токена выбери владельца репозиториев и нужные репозитории в Repository access. Достаточно Contents: Read-only. Токен хранится в памяти до выхода из процесса.")
          .setView(token).setNeutralButton("Настроить токен",(w,i)->tokenSettings()).setNegativeButton("Отмена",null).setPositiveButton("Подключить",(w,i)->{String value=token.getText().toString().trim();token.setText("");if(value.isEmpty())say("Введи токен GitHub");else lib.connectAccount(value);}).create();
        d.show();d.getWindow().addFlags(WindowManager.LayoutParams.FLAG_SECURE);
    }
    private void pick(List<Item> list){pick(list,false);}
    private void pick(List<Item> list,boolean chooseFolder){
        if(lib.busy){say("Дождись завершения текущей операции");return;}if(list.isEmpty())return;
        if(list.size()==1&&lib.account.isEmpty()&&list.get(0).isPrivate()){
            Item a=list.get(0);dialog().setTitle("Закрытый релиз").setMessage("Войди в GitHub в браузере или подключи токен для загрузки здесь.")
              .setPositiveButton("Подключить",(d,n)->auth()).setNegativeButton("В браузере",(d,n)->{try{startActivity(new Intent(Intent.ACTION_VIEW,Uri.parse(a.url())));}catch(Exception e){say("Браузер недоступен");}}).show();return;
        }
        boolean useDownloads=Build.VERSION.SDK_INT>=29 && !chooseFolder && list.stream().allMatch(item->item.kind().equals("APK"));
        if(list.size()>1){
            long bytes=0;boolean needsAccess=false;for(Item a:list){bytes+=a.size;needsAccess|=a.isPrivate();}
            String text="Файлов: "+list.size()+". Общий размер: "+android.text.format.Formatter.formatFileSize(this,bytes)+".";
            if(needsAccess&&lib.account.isEmpty()){
                dialog().setTitle("Скачать список").setMessage(text+" Для закрытых релизов нужен доступ GitHub.")
                  .setPositiveButton("Подключить",(d,n)->auth()).setNegativeButton("Отмена",null).show();return;
            }
            AlertDialog.Builder confirm=dialog().setTitle("Скачать список").setMessage(text).setNegativeButton("Отмена",null);
            if(useDownloads)confirm.setPositiveButton("В «Загрузки»",(d,n)->saveToDownloads(list))
                .setNeutralButton("Другая папка",(d,n)->folder(list));
            else confirm.setPositiveButton("Выбрать папку",(d,n)->folder(list));
            confirm.show();
        }else if(useDownloads)saveToDownloads(list);
        else folder(list);
    }
    private void saveToDownloads(List<Item> items){
        if(Build.VERSION.SDK_INT<30 || Environment.isExternalStorageManager() || lib.prefs.getBoolean("fileAccessPrompted",false)){
            lib.download(items,null);
            return;
        }
        dialog().setTitle("Доступ ко всем файлам")
            .setMessage("Открыть системные настройки доступа для WinterInstaller? Для сохранения APK в «Загрузки» этот доступ необязателен.")
            .setPositiveButton("Открыть настройки",(dialog,which)->{
                lib.prefs.edit().putBoolean("fileAccessPrompted",true).apply();
                remember(items);
                if(!openFileAccessSettings(true))downloadSelection(null);
            })
            .setNegativeButton("Сохранить сразу",(dialog,which)->{
                lib.prefs.edit().putBoolean("fileAccessPrompted",true).apply();
                lib.download(items,null);
            })
            .setNeutralButton("Отмена",null).show();
    }
    private boolean openFileAccessSettings(boolean resumeDownload){
        if(Build.VERSION.SDK_INT<30)return false;
        Intent appSettings=new Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,Uri.parse("package:"+getPackageName()));
        Intent allApps=new Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION);
        for(Intent target:new Intent[]{appSettings,allApps}){
            try{
                if(resumeDownload)startActivityForResult(target,ACCESS_FOR_DOWNLOAD);
                else startActivity(target);
                return true;
            }catch(ActivityNotFoundException | SecurityException ignored){}
        }
        return false;
    }
    private void remember(List<Item> items){
        selection.clear();
        for(Item item:items)selection.add(item.key);
    }
    private void downloadSelection(Uri folder){
        ArrayList<Item> items=new ArrayList<>();
        for(String key:selection){
            Item item=lib.entries.get(key);
            if(item==null){selection.clear();say("Открой каталог заново и проверь доступ к выбранным файлам");return;}
            items.add(item);
        }
        selection.clear();
        lib.download(items,folder);
    }
    private Intent startInLastFolder(Intent intent){
        String tree=lib.prefs.getString("lastFolder",null);
        if(tree!=null){
            Uri uri=Uri.parse(tree);
            intent.putExtra(android.provider.DocumentsContract.EXTRA_INITIAL_URI,
                android.provider.DocumentsContract.buildDocumentUriUsingTree(uri,android.provider.DocumentsContract.getTreeDocumentId(uri)));
        }else if(Build.VERSION.SDK_INT==28 && Intent.ACTION_OPEN_DOCUMENT_TREE.equals(intent.getAction())){
            intent.putExtra(DocumentsContract.EXTRA_INITIAL_URI,
                DocumentsContract.buildDocumentUri("com.android.externalstorage.documents","primary:"+Environment.DIRECTORY_DOWNLOADS));
        }
        return intent;
    }
    private void folder(List<Item> list){
        remember(list);
        try{startActivityForResult(startInLastFolder(new Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION|Intent.FLAG_GRANT_WRITE_URI_PERMISSION|Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)),FOLDER);}
        catch(Exception e){say("Системный выбор папки недоступен");}
    }
    @Override protected void onActivityResult(int request,int result,Intent data){
        super.onActivityResult(request,result,data);
        if(request==INSTALL_ACCESS){
            Item item=lib.entries.get(pendingInstallKey);
            pendingInstallKey=null;
            if(!getPackageManager().canRequestPackageInstalls()){say("Установка не разрешена");return;}
            if(item!=null && lib.saved(item)!=null)install(item,lib.saved(item));
            return;
        }
        if(request==ACCESS_FOR_DOWNLOAD){
            downloadSelection(null);
            return;
        }
        if(result!=RESULT_OK||data==null||data.getData()==null){
            if(request==FOLDER)selection.clear();
            return;
        }
        if(request==IMPORT){
            Uri uri=data.getData();
            try{
                getContentResolver().takePersistableUriPermission(uri,Intent.FLAG_GRANT_READ_URI_PERMISSION);
                String name=null;
                try(android.database.Cursor c=getContentResolver().query(uri,new String[]{android.provider.OpenableColumns.DISPLAY_NAME},null,null,null)){
                    if(c!=null&&c.moveToFirst())name=c.getString(0);
                }
                if(name==null||!name.toLowerCase(Locale.ROOT).endsWith(".apk")){say("Выбери файл с расширением .apk");return;}
                final String file=name.substring(0,name.length()-4)+".apk";
                EditText title=new EditText(this);title.setSingleLine(true);title.setText(name.substring(0,name.length()-4));title.selectAll();
                dialog().setTitle("Название приложения").setView(title).setPositiveButton("Добавить",(w,i)->{
                    String text=title.getText().toString().trim();lib.importApk(uri,text.isEmpty()?file:text,file);
                }).setNegativeButton("Отмена",null).show();
            }catch(Exception e){say("Не удалось открыть выбранный APK");}
            return;
        }
        if(request!=FOLDER)return;
        Uri uri=data.getData();
        try{getContentResolver().takePersistableUriPermission(uri,data.getFlags()&(Intent.FLAG_GRANT_READ_URI_PERMISSION|Intent.FLAG_GRANT_WRITE_URI_PERMISSION));}catch(SecurityException ignored){}
        lib.prefs.edit().putString("lastFolder",uri.toString()).apply();
        downloadSelection(uri);
    }
    private void say(String text){Toast.makeText(this,text,Toast.LENGTH_LONG).show();}
    @Override public void changed(boolean catalog){
        if(lib.confirmation!=null && lib.listener==this){
            Intent confirmation=lib.confirmation;
            lib.confirmation=null;
            try{startActivity(confirmation);}catch(ActivityNotFoundException e){say("Системное окно установки недоступно");}
        }
        if(catalog)drawRows();progress.setText(lib.status);stop.setVisibility(lib.downloading?View.VISIBLE:View.GONE);progress.setVisibility(lib.status.isEmpty()?View.GONE:View.VISIBLE);}
}
