package gmd.wintersnow.installer;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.io.IOException;
import java.util.LinkedHashSet;
import java.util.Set;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/** Finds only the author's private repositories visible to this GitHub account. */
final class PrivateCatalog {
    interface Api { String get(String path) throws IOException; }

    private static final Pattern REPOSITORY = Pattern.compile(
        "(?i)(?:(?:https://github\\.com/)?" + Pattern.quote(Item.OWNER)
            + "/)?([a-z0-9_-][a-z0-9_.-]{0,99})/?"
    );

    static String repositoryName(String input) {
        Matcher match = REPOSITORY.matcher(input.trim());
        return match.matches() ? match.group(1) : null;
    }

    static String login(Api api) throws IOException, JSONException {
        return new JSONObject(api.get("user")).getString("login");
    }

    private static String authorRepository(JSONObject item) throws JSONException {
        String name = item.getString("name");
        boolean owned = Item.OWNER.equalsIgnoreCase(item.getJSONObject("owner").getString("login"));
        return owned && item.getBoolean("private") && name.equals(repositoryName(name)) ? name : null;
    }

    private static void collect(JSONArray page, Set<String> names) throws JSONException {
        for (int i = 0; i < page.length(); i++) {
            String name = authorRepository(page.getJSONObject(i));
            if (name != null) names.add(name);
        }
    }

    static String checkLink(Api api, String input) throws IOException, JSONException {
        String name = repositoryName(input);
        if (name == null) throw new IOException("Укажи название или ссылку на репозиторий автора.");
        String actual = authorRepository(new JSONObject(api.get("repos/" + Item.OWNER + "/" + name)));
        if (actual == null) throw new IOException("Выбери закрытый репозиторий автора.");
        return actual;
    }

    static Set<String> discover(Api api) throws IOException, JSONException {
        Set<String> names = new LinkedHashSet<>();
        for (int page = 1; ; page++) {
            JSONArray items = new JSONArray(api.get("user/repos?visibility=private"
                + "&affiliation=owner,collaborator,organization_member&per_page=100&page=" + page));
            collect(items, names);
            if (items.length() < 100) break;
        }
        // Some authorized repositories are available through owner-scoped search only.
        if (names.isEmpty()) {
            for (int page = 1; page <= 10; page++) {
                String path = "search/repositories?q=user%3A" + Item.OWNER
                    + "+is%3Aprivate&per_page=100&page=" + page;
                JSONArray items = new JSONObject(api.get(path)).getJSONArray("items");
                collect(items, names);
                if (items.length() < 100) break;
            }
        }
        return names;
    }
}
