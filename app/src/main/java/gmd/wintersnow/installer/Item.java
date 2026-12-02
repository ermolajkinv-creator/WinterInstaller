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
    final String packageId,versionName;
    final long versionCode;
    Item(JSONObject j) throws JSONException {
        key=j.getString("key"); title=j.getString("title"); repo=j.getString("repo"); tag=j.getString("tag");
        file=j.getString("file"); sha=j.getString("sha"); date=j.getString("date"); id=j.getLong("id"); size=j.getLong("size");
        packageId=j.optString("packageId"); versionName=j.optString("versionName"); versionCode=j.optLong("versionCode",0);
        boolean local=repo.equals("device");
        if ((!local && (!repo.matches("[A-Za-z0-9_-][A-Za-z0-9_.-]{0,99}") || !file.matches("[A-Za-z0-9_.-]+"))) || (local && (!file.endsWith(".apk") || file.contains("/") || file.contains("\\"))) || !sha.matches("[0-9a-f]{64}") || size<=0 || id<=0) throw new JSONException("Некорректный файл релиза");
    }
    // GitHub asset labels carry the package identity separately from the visible title.
    static JSONObject release(String repo, String tag, String date, JSONObject asset, String legacyKey) throws JSONException {
        String file=asset.getString("name");
        String digest=asset.optString("digest");
        if(!digest.matches("sha256:[0-9a-f]{64}"))return null;
        String[] parts=asset.optString("label").split("\\|",-1);
        boolean labeled=file.endsWith(".apk") && parts.length==5 && parts[0].equals("winter-apk")
            && parts[1].matches("[A-Za-z][A-Za-z0-9_]*(\\.[A-Za-z][A-Za-z0-9_]*)+")
            && parts[2].matches("[1-9][0-9]{0,9}") && !parts[3].trim().isEmpty() && !parts[4].trim().isEmpty();
        if(labeled && parts[1].equals("gmd.wintersnow.installer") && !INSTALLER.equals(repo))return null;
        if(legacyKey==null && (!labeled || publicRepository(repo)))return null;
        String key=legacyKey!=null?legacyKey:"apk."+parts[1];
        JSONObject item=new JSONObject().put("key",key).put("title",legacyKey!=null?legacyKey:parts[4])
            .put("repo",repo).put("tag",tag).put("date",date).put("file",file).put("sha",digest.substring(7))
            .put("size",asset.getLong("size")).put("id",asset.getLong("id"));
        if(labeled)item.put("packageId",parts[1]).put("versionCode",Long.parseLong(parts[2])).put("versionName",parts[3]);
        return item;
    }
    int compareRelease(Item other) {
        if(!packageId.isEmpty() && packageId.equals(other.packageId) && versionCode!=other.versionCode)
            return Long.compare(versionCode,other.versionCode);
        int ordered=date.compareTo(other.date);
        if(ordered!=0)return ordered;
        return Boolean.compare(!packageId.isEmpty(),!other.packageId.isEmpty());
    }
    String kind() {return file.substring(file.lastIndexOf('.')+1).toUpperCase(Locale.ROOT);}
    boolean mod() {return file.endsWith(".geode");}
    String url() {return "https://github.com/"+OWNER+"/"+repo+"/releases/tag/"+android.net.Uri.encode(tag);}
    String shortVersion() {
        if(!versionName.isEmpty())return versionName;
        if(tag.startsWith("winter-integrations-") || tag.startsWith("winter-apps-")) {
            java.util.regex.Matcher m=java.util.regex.Pattern.compile("(\\d+\\.\\d+\\.\\d+)").matcher(file);
            if(m.find())return m.group(1);
        }
        return tag;
    }
}
