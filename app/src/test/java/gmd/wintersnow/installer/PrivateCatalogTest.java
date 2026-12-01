package gmd.wintersnow.installer;

import org.junit.Test;
import java.io.IOException;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import static org.junit.Assert.*;

public class PrivateCatalogTest {
    private static String repo(String name,String owner,boolean hidden){
        return "{\"name\":\""+name+"\",\"private\":"+hidden+",\"owner\":{\"login\":\""+owner+"\"}}";
    }
    @Test public void discoversAuthorizedPrivateReleaseFromSearch() throws Exception {
        List<String> paths=new ArrayList<>();
        PrivateCatalog.Api api=path->{
            paths.add(path);
            if(path.equals("user"))return "{\"login\":\"viewer\"}";
            if(path.startsWith("user/repos?"))return "[]";
            if(path.startsWith("search/repositories?"))return "{\"items\":["+repo("demo",Item.OWNER,true)+","
                +repo("other","different-owner",true)+","+repo("public",Item.OWNER,false)+"]}";
            throw new AssertionError(path);
        };
        assertEquals("viewer",PrivateCatalog.login(api));
        assertEquals(Collections.singleton("demo"),PrivateCatalog.discover(api));
        assertEquals(3,paths.size());
    }
    @Test public void emptyAccessStaysEmpty() throws Exception {
        assertTrue(PrivateCatalog.discover(path->path.startsWith("user/repos?")?"[]":"{\"items\":[]}").isEmpty());
    }
    @Test public void followsPaginationWithoutAnExtraSearch() throws Exception {
        String row=repo("unused","different-owner",true);
        String full="["+String.join(",",Collections.nCopies(100,row))+"]";
        assertEquals(Collections.singleton("demo"),PrivateCatalog.discover(path->{
            if(path.endsWith("&page=1")&&path.startsWith("user/repos?"))return full;
            if(path.endsWith("&page=2")&&path.startsWith("user/repos?"))return "["+repo("demo",Item.OWNER,true)+"]";
            throw new AssertionError(path);
        }));
    }
    @Test public void directLinkRequiresAccessToTheAuthorsRepository() throws Exception {
        String link="https://github.com/"+Item.OWNER+"/demo";
        assertEquals("demo",PrivateCatalog.checkLink(path->{
            assertEquals("repos/"+Item.OWNER+"/demo",path);
            return repo("demo",Item.OWNER,true);
        },link));
        assertThrows(IOException.class,()->PrivateCatalog.checkLink(path->{throw new IOException("404");},link));
        assertThrows(IOException.class,()->PrivateCatalog.checkLink(path->repo("demo","other",true),link));
        assertNull(PrivateCatalog.repositoryName("https://elsewhere.invalid/demo"));
    }
}
