package gmd.wintersnow.installer;

import org.json.*;
import java.util.Locale;

final class Item {
    static final String OWNER="ermolajkinv-creator";
    static final String INSTALLER="WinterInstaller";
    static final String BLUELETT="Bluelett";
    static final String GAMES="PhoneCaseSimulator";
    static boolean publicRepository(String repo) {
        return INSTALLER.equals(repo) || GAMES.equals(repo) || BLUELETT.equals(repo);
    }
    boolean isPrivate() {
        return !repo.equals("device") && !publicRepository(repo);
    }
    final String key, title, repo, tag, file, sha, date;
    final long id,size;
    Item(JSONObject j) throws JSONException {
        key=j.getString("key"); title=j.getString("title"); repo=j.getString("repo"); tag=j.getString("tag");
        file=j.getString("file"); sha=j.getString("sha"); date=j.getString("date"); id=j.getLong("id"); size=j.getLong("size");
        boolean local=repo.equals("device");
        if ((!local && (!repo.matches("[A-Za-z0-9_-][A-Za-z0-9_.-]{0,99}") || !file.matches("[A-Za-z0-9_.-]+"))) || (local && (!file.endsWith(".apk") || file.contains("/") || file.contains("\\"))) || !sha.matches("[0-9a-f]{64}") || size<=0 || id<=0) throw new JSONException("Некорректный файл релиза");
    }
    String kind() {return file.substring(file.lastIndexOf('.')+1).toUpperCase(Locale.ROOT);}
    boolean mod() {return file.endsWith(".geode");}
    String url() {return "https://github.com/"+OWNER+"/"+repo+"/releases/tag/"+android.net.Uri.encode(tag);}
    String shortVersion() {
        if(tag.startsWith("winter-integrations-") || tag.startsWith("winter-apps-")) {
            java.util.regex.Matcher m=java.util.regex.Pattern.compile("(\\d+\\.\\d+\\.\\d+)").matcher(file);
            if(m.find())return m.group(1);
        }
        return tag;
    }
}
