package android.content;

import java.util.LinkedHashMap;
import java.util.Map;

/** Minimal JDBC test adapter, never packaged in the app. */
public final class ContentValues {
    public final Map<String, Object> data = new LinkedHashMap<>();
    public ContentValues(int count) {}
    public void put(String key, String value) { data.put(key, value); }
    public void put(String key, Integer value) { data.put(key, value); }
    public void put(String key, Long value) { data.put(key, value); }
    public void put(String key, byte[] value) { data.put(key, value); }
}
