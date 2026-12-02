package gmd.wintersnow.installer;

import org.json.JSONObject;
import org.junit.Test;
import static org.junit.Assert.*;

public class ItemTest {
    private JSONObject asset(String label) throws Exception {
        return new JSONObject().put("name","game.apk").put("digest","sha256:"+String.join("", java.util.Collections.nCopies(64,"a")))
            .put("label",label).put("size",24000).put("id",123);
    }
    private Item release(String label,String date) throws Exception {
        return new Item(Item.release("authorized-games","v1",date,asset(label),null));
    }
    @Test public void followsVersionCodeAcrossRenamesAndOlderUploadDates() throws Exception {
        Item first=release("winter-apk|example.cat.game|24|2.0|Cat","2026-02-01");
        Item next=release("winter-apk|example.cat.game|25|2.1|Кот","2026-01-01");
        assertEquals(first.key,next.key);
        assertEquals("Кот",next.title);
        assertEquals("2.1",next.shortVersion());
        assertTrue(next.compareRelease(first)>0);
        assertTrue(next.isPrivate());
    }
    @Test public void ignoresUnrecognizedAssetsAndPreservesLegacyEntries() throws Exception {
        assertNull(Item.release("authorized-games","v1","",asset("other"),null));
        assertNull(Item.release(Item.GAMES,"v1","",asset("winter-apk|test.game|9|3|Example"),null));
        assertNull(Item.release("authorized-games","v1","",asset("winter-apk|gmd.wintersnow.installer|99|99|Installer"),null));
        Item old=new Item(Item.release(Item.GAMES,"old","",asset(""),"Legacy"));
        assertEquals("Legacy",old.title);
        assertEquals(0,old.versionCode);
    }
}
