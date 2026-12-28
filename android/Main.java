package local.witcue.assemblium;

import android.app.*;
import android.content.*;
import android.graphics.*;
import android.graphics.drawable.*;
import android.net.Uri;
import android.os.Bundle;
import android.os.SystemClock;
import android.view.*;
import android.view.inputmethod.*;
import android.webkit.*;
import android.widget.*;
import java.io.*;
import java.util.*;
import java.util.concurrent.*;
import org.json.*;

public class Main extends Activity {
    static class Tab {
        ArrayList<String> pages = new ArrayList<>(Collections.singletonList(""));
        int pos;
        boolean interactive;
        String url() { return pages.get(pos); }
    }
    final ArrayList<Tab> tabs = new ArrayList<>();
    Tab tab;
    SharedPreferences prefs;
    LinearLayout root, content;
    FrameLayout frame;
    EditText address;
    TextView count, mode, star, refresh;
    ProgressBar progress;
    WebView web;
    int bg, ink, dim, card, mint, accent;
    volatile int seq;
    volatile Process process;
    ExecutorService worker = Executors.newSingleThreadExecutor();

    int dp(int n) { return Math.round(n * getResources().getDisplayMetrics().density); }
    GradientDrawable shape(int color,int r) {
        GradientDrawable g=new GradientDrawable();
        g.setColor(color); g.setCornerRadius(dp(r)); return g;
    }
    TextView text(String s,int size,int color) {
        TextView v=new TextView(this);
        v.setText(s); v.setTextSize(size); v.setTextColor(color);
        v.setGravity(Gravity.CENTER_VERTICAL); v.setPadding(dp(12),dp(8),dp(12),dp(8));
        return v;
    }
    TextView button(String s,String description,Runnable action) {
        TextView v=text(s,22,ink); v.setGravity(Gravity.CENTER);
        v.setContentDescription(description); v.setMinHeight(dp(48)); v.setMinWidth(dp(44));
        v.setOnClickListener(x->action.run()); v.setFocusable(true);
        v.setBackground(new RippleDrawable(android.content.res.ColorStateList.valueOf(0x3300ad93),null,shape(-1,24)));
        return v;
    }
    LinearLayout row() { LinearLayout l=new LinearLayout(this); l.setGravity(Gravity.CENTER_VERTICAL);return l; }
    void flex(LinearLayout l,View v,int h){ l.addView(v,new LinearLayout.LayoutParams(0,dp(h),1)); }
    void palette() {
        boolean dark=prefs.getBoolean("dark",true);
        bg=dark?0xff0c151e:0xfff3f7fa; card=dark?0xff182632:0xffffffff;
        ink=dark?0xffedf6fa:0xff112c39; dim=dark?0xffa6bac9:0xff446374;
        accent=dark?0xff66e6c0:0xff006d5c; mint=dark?0xff153c39:0xffd1f6eb;
    }
    public void onCreate(Bundle state) {
        super.onCreate(state);
        prefs=getSharedPreferences("browser",MODE_PRIVATE);
        palette();
        root=new LinearLayout(this); root.setOrientation(1); root.setBackgroundColor(bg);
        root.setOnApplyWindowInsetsListener((v,i)->{
            Insets a=i.getInsets(WindowInsets.Type.systemBars()|WindowInsets.Type.ime());
            v.setPadding(a.left+dp(8),a.top+dp(6),a.right+dp(8),a.bottom);return i;
        });
        LinearLayout bar=row(); bar.setBackground(shape(card,26));
        mode=button("A","Switch page engine",this::toggle);
        mode.setTextColor(accent); mode.setTypeface(Typeface.DEFAULT_BOLD); bar.addView(mode);
        address=new EditText(this); address.setSingleLine(); address.setSelectAllOnFocus(true);
        address.setHint("Search or enter address"); address.setTextSize(16);
        address.setBackground(null);address.setPadding(dp(4),0,0,0);
        address.setTextColor(ink);address.setHintTextColor(dim);address.setInputType(17);
        address.setImeOptions(EditorInfo.IME_ACTION_GO);flex(bar,address,48);
        address.setOnEditorActionListener((v,a,e)->{submit();return true;});
        refresh=button("↻","Reload or go",()->{if(address.hasFocus())submit();else showPage();});
        bar.addView(refresh);
        address.setOnFocusChangeListener((v,f)->refresh.setText(f?"→":"↻"));
        star=button("☆","Bookmark",this::bookmark);bar.addView(star);
        root.addView(bar);
        progress=new ProgressBar(this,null,android.R.attr.progressBarStyleHorizontal);
        progress.setIndeterminate(true);progress.setIndeterminateTintList(android.content.res.ColorStateList.valueOf(accent));
        root.addView(progress,-1,dp(3));
        frame=new FrameLayout(this);root.addView(frame,new LinearLayout.LayoutParams(-1,0,1));
        LinearLayout nav=row();
        flex(nav,button("‹","Back",()->move(-1)),54);
        flex(nav,button("›","Forward",()->move(1)),54);
        TextView home=button("⌂","Home",()->visit(""));home.setTextColor(accent);flex(nav,home,54);
        count=button("1","Tabs",this::chooseTab);count.setTextSize(17);
        count.setOnLongClickListener(v->{newTab();return true;});flex(nav,count,54);
        flex(nav,button("•••","Menu",this::menu),54);root.addView(nav);
        setContentView(root);
        if(!prefs.getBoolean("dark",true))getWindow().getInsetsController().setSystemBarsAppearance(24,24);
        root.setFocusableInTouchMode(true);root.requestFocus();
        tab=new Tab();tabs.add(tab);
        if(state==null&&getIntent().getBooleanExtra("testGoogle",false)){tab.pages.add("https://google.com");tab.pos++;}
        if(state!=null){String u=state.getString("url","");if(!u.isEmpty()){tab.pages.add(u);tab.pos++;}}
        showPage();
    }
    public void onSaveInstanceState(Bundle b){super.onSaveInstanceState(b);b.putString("url",tab.url());}
    void submit(){
        String q=address.getText().toString().trim();
        if(q.isEmpty()){visit("");return;}
        if(!q.contains("://")) q=q.contains(".")&&!q.contains(" ")?"https://"+q:"https://www.google.com/search?q="+Uri.encode(q);
        visit(q);
    }
    void visit(String u){
        if(!u.isEmpty()&&(!u.startsWith("https://")||Uri.parse(u).getHost()==null)){toast("Use an HTTPS address");return;}
        if(!u.equals(tab.url())){
            while(tab.pages.size()>tab.pos+1)tab.pages.remove(tab.pages.size()-1);
            tab.pages.add(u);tab.pos++;
            if(tab.pages.size()>80){tab.pages.remove(0);tab.pos--;}
        }
        showPage();
    }
    void move(int step){
        if(web!=null&&((step<0&&web.canGoBack())||(step>0&&web.canGoForward()))){web.goBackOrForward(step);return;}
        int p=tab.pos+step;if(p>=0&&p<tab.pages.size()){tab.pos=p;showPage();}
    }
    public void onBackPressed(){if(tab.pos>0||(web!=null&&web.canGoBack()))move(-1);else if(tabs.size()>1)closeTab();else finish();}
    void newTab(){tab=new Tab();tabs.add(tab);showPage();}
    void closeTab(){int n=tabs.indexOf(tab);tabs.remove(tab);if(tabs.isEmpty())newTab();else{tab=tabs.get(Math.max(0,n-1));showPage();}}
    AlertDialog.Builder dialog(String title){return new AlertDialog.Builder(this,prefs.getBoolean("dark",true)?android.R.style.Theme_Material_Dialog_Alert:android.R.style.Theme_Material_Light_Dialog_Alert).setTitle(title);}
    void chooseTab(){
        String[] a=new String[tabs.size()];
        for(int i=0;i<a.length;i++){Tab t=tabs.get(i);a[i]=(t==tab?"●  ":"")+(t.url().isEmpty()?"Start page":t.url());}
        dialog("Tabs").setItems(a,(x,i)->{tab=tabs.get(i);showPage();}).setPositiveButton("New tab",(x,i)->newTab()).setNegativeButton("Close tab",(x,i)->closeTab()).show();
    }
    ArrayList<String> list(String key){
        ArrayList<String> a=new ArrayList<>();
        try{JSONArray j=new JSONArray(prefs.getString(key,"[]"));for(int i=0;i<j.length();i++)a.add(j.getString(i));}catch(JSONException ignored){}
        return a;
    }
    void save(String key,ArrayList<String> a){prefs.edit().putString(key,new JSONArray(a).toString()).apply();}
    void mark(){boolean yes=list("Bookmarks").contains(tab.url());star.setText(yes?"★":"☆");star.setTextColor(yes?accent:dim);}
    void bookmark(){
        if(tab.url().isEmpty()){saved("Bookmarks");return;}
        ArrayList<String> a=list("Bookmarks");if(!a.remove(tab.url()))a.add(0,tab.url());save("Bookmarks",a);mark();
    }
    void saved(String key){
        ArrayList<String> a=list(key);if(a.isEmpty()){toast("No "+key.toLowerCase(Locale.ROOT)+" yet");return;}
        AlertDialog.Builder b=dialog(key).setItems(a.toArray(new String[0]),(x,i)->visit(a.get(i)));
        if(key.equals("History"))b.setNegativeButton("Clear history",(x,i)->{prefs.edit().remove(key).apply();toast("History cleared");});
        b.show();
    }
    void toast(String s){Toast.makeText(this,s,Toast.LENGTH_SHORT).show();}
    void toggle(){tab.interactive=!tab.interactive;showPage();toast(tab.interactive?"Android WebView":"Assemblium reader");}
    void menu(){
        String[] a={"New tab","Bookmarks","History",tab.interactive?"Use Assemblium reader":"Use Android WebView","Share link","Copy link","Find in page","Text size","Close tab"};
        dialog("Assemblium").setItems(a,(x,i)->{
            switch(i){
                case 0:newTab();break; case 1:saved("Bookmarks");break;case 2:saved("History");break;case 3:toggle();break;
                case 4:if(!tab.url().isEmpty())startActivity(Intent.createChooser(new Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT,tab.url()),"Share"));break;
                case 5:((ClipboardManager)getSystemService(CLIPBOARD_SERVICE)).setPrimaryClip(ClipData.newPlainText("URL",tab.url()));break;
                case 6:find();break;
                case 7:dialog("Text size").setItems(new String[]{"Small","Medium","Large"},(d,n)->{prefs.edit().putInt("size",15+n*3).apply();showPage();}).show();break;
                case 8:closeTab();
            }
        }).show();
    }
    void find(){
        EditText input=new EditText(this);input.setSingleLine();input.setHint("Find text");input.setTextColor(ink);
        dialog("Find in page").setView(input).setPositiveButton("Find",(d,i)->{
            String q=input.getText().toString();if(q.isEmpty())return;
            if(web!=null){web.findAllAsync(q);return;}
            for(int k=0;k<content.getChildCount();k++){
                View v=content.getChildAt(k);if(!(v instanceof TextView))continue;
                TextView t=(TextView)v;String s=t.getText().toString();
                java.util.regex.Matcher m=java.util.regex.Pattern.compile(java.util.regex.Pattern.quote(q),66).matcher(s);
                if(m.find()){android.text.SpannableString h=new android.text.SpannableString(s);h.setSpan(new android.text.style.BackgroundColorSpan(0xff008977),m.start(),m.end(),33);t.setText(h);
                    final int off=m.start();t.post(()->{if(t.getLayout()!=null)((ScrollView)content.getParent()).smoothScrollTo(0,t.getTop()+t.getLayout().getLineTop(t.getLayout().getLineForOffset(off)));});return;}
            }toast("No match");
        }).show();
    }
    void block(String s,Runnable r){
        TextView t=text(s,16,ink);t.setBackground(shape(card,15));t.setMinHeight(dp(54));
        t.setOnClickListener(v->r.run());LinearLayout.LayoutParams p=new LinearLayout.LayoutParams(-1,-2);p.topMargin=dp(8);content.addView(t,p);
    }
    void home(){
        content.setPadding(dp(10),dp(48),dp(10),dp(16));
        TextView logo=text(" A /",34,accent);logo.setTypeface(Typeface.DEFAULT_BOLD);logo.setBackground(shape(mint,22));
        content.addView(logo,dp(86),dp(76));
        TextView title=text("Assemblium",32,ink);title.setTypeface(Typeface.DEFAULT_BOLD);content.addView(title);
        content.addView(text(tab.interactive?"Android WebView":"Reader mode  ·  Assemblium 0.10.1",14,dim));
        block("⌕    Search or enter address",()->{address.requestFocus();((InputMethodManager)getSystemService(INPUT_METHOD_SERVICE)).showSoftInput(address,0);});
        content.addView(text("QUICK LINKS",12,accent));
        block("Google     ↗",()->visit("https://google.com"));
        block("Wikipedia     ↗",()->visit("https://en.wikipedia.org"));
        block("GitHub     ↗",()->visit("https://github.com/abedelez/assemblium"));
        block("★    Bookmarks",()->saved("Bookmarks"));
        block("↺    History",()->saved("History"));
    }
    void showPage(){
        int id=++seq;Process last=process;if(last!=null)last.destroyForcibly();
        frame.removeAllViews();if(web!=null){web.stopLoading();web.destroy();web=null;}
        root.requestFocus();((InputMethodManager)getSystemService(INPUT_METHOD_SERVICE)).hideSoftInputFromWindow(address.getWindowToken(),0);
        String u=tab.url();address.setText(u);address.setSelection(0);
        count.setText("▢ "+tabs.size());mark();mode.setText(tab.interactive?"W":"A");
        progress.setVisibility(View.INVISIBLE);
        if(!u.isEmpty()){
            ArrayList<String> a=list("History");a.remove(u);a.add(0,u);if(a.size()>100)a.remove(a.size()-1);save("History",a);
            progress.setVisibility(View.VISIBLE);
            if(tab.interactive){interactive(u,id);return;}
        }
        ScrollView scroll=new ScrollView(this);content=new LinearLayout(this);content.setOrientation(1);
        scroll.addView(content);frame.addView(scroll);
        if(u.isEmpty()){home();return;}
        content.addView(text("Reading "+Uri.parse(u).getHost()+"…",16,dim));
        long start=SystemClock.elapsedRealtime();
        worker.execute(()->{
            if(id!=seq)return;
            try{
                JSONObject j=read(u,id);
                runOnUiThread(()->{if(id==seq){progress.setVisibility(View.INVISIBLE);render(j,u);
                    android.util.Log.i("AsmPerf","status "+j.optInt("status")+" reader_ms "+(SystemClock.elapsedRealtime()-start));}});
            }catch(Exception ex){runOnUiThread(()->{if(id==seq){progress.setVisibility(View.INVISIBLE);content.removeAllViews();
                content.addView(text("Reader could not open this page",21,ink));
                block("Try again",this::showPage);block("Open in Android WebView",this::toggle);}});}
        });
    }
    void interactive(String u,int id){
        web=new WebView(this);frame.addView(web);WebSettings s=web.getSettings();
        s.setAllowFileAccess(false);s.setAllowContentAccess(false);s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);s.setTextZoom(prefs.getInt("size",18)*100/18);
        s.setBuiltInZoomControls(true);s.setDisplayZoomControls(false);
        web.setWebViewClient(new WebViewClient(){
            public boolean shouldOverrideUrlLoading(WebView v,WebResourceRequest r){return !"https".equals(r.getUrl().getScheme());}
            public void onPageStarted(WebView v,String url,Bitmap b){if(id==seq){address.setText(url);tab.pages.set(tab.pos,url);mark();progress.setVisibility(View.VISIBLE);}}
            public void onPageFinished(WebView v,String url){if(id==seq)progress.setVisibility(View.INVISIBLE);}
        });web.loadUrl(u);
    }
    void copy(String asset,File dest)throws Exception{
        if(dest.isFile()&&dest.length()>0)return;
        dest.getParentFile().mkdirs();File tmp=File.createTempFile("asm","tmp",dest.getParentFile());
        try(InputStream in=getAssets().open(asset);OutputStream out=new FileOutputStream(tmp)){
            byte[] b=new byte[32768];int n;while((n=in.read(b))>0)out.write(b,0,n);
        }
        if(asset.equals("engine"))tmp.setExecutable(true,true);
        tmp.setReadOnly();if(!tmp.renameTo(dest))throw new IOException();
    }
    JSONObject read(String u,int id)throws Exception{
        File d=new File(getFilesDir(),"reader-0101");d.mkdirs();
        copy("engine",new File(d,"engine"));copy("ca",new File(d,"etc/ssl/certs/ca-certificates.crt"));
        File dns=new File(d,"etc/resolv.conf");
        if(!dns.exists())try(FileWriter w=new FileWriter(dns)){w.write("nameserver 8.8.8.8\nnameserver 8.8.4.4\n");}
        String lib=getApplicationInfo().nativeLibraryDir;
        ProcessBuilder pb=new ProcessBuilder(lib+"/libengine.so","-L",d.getPath(),"./engine","--headless","--json",u).directory(d);
        pb.environment().put("HOME",d.getPath());pb.environment().put("LD_LIBRARY_PATH",lib);
        File out=new File(d,"result");pb.redirectOutput(out);pb.redirectError(new File("/dev/null"));
        if(id!=seq)throw new IOException();
        Process p=process=pb.start();
        try{
            if(!p.waitFor(25,TimeUnit.SECONDS)||p.exitValue()!=0||out.length()>5000000||out.length()==0)throw new IOException();
            return new JSONObject(new String(java.nio.file.Files.readAllBytes(out.toPath()),"UTF-8"));
        }finally{p.destroyForcibly();out.delete();process=null;}
    }
    void render(JSONObject j,String url){
        content.removeAllViews();content.addView(text("ASSEMBLIUM   /   READER",12,accent));
        TextView title=text(j.optString("title"),25,ink);title.setTypeface(Typeface.DEFAULT_BOLD);content.addView(title);
        TextView body=text(j.optString("markdown"),prefs.getInt("size",18),ink);body.setTextIsSelectable(true);body.setLineSpacing(0,1.2f);content.addView(body);
        block("Open interactive page  ·  WebView",this::toggle);
        JSONArray a=j.optJSONArray("links");if(a==null)return;
        int end=Math.min(100,a.length());
        for(int i=0;i<end;i++){
            JSONObject item=a.optJSONObject(i);if(item==null)continue;
            String href=item.optString("href");if(!href.startsWith("https://"))continue;
            String label=item.optString("text");
            TextView t=text("↗   "+(label.isEmpty()?href:label),16,accent);t.setMaxLines(2);t.setMinHeight(dp(48));
            t.setOnClickListener(v->visit(href));content.addView(t);
        }
    }
    public void onDestroy(){
        seq++;Process p=process;if(p!=null)p.destroyForcibly();worker.shutdownNow();
        if(web!=null){frame.removeAllViews();web.destroy();}super.onDestroy();
    }
}
