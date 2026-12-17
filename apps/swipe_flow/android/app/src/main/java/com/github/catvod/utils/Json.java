package com.github.catvod.utils;

import com.google.gson.Gson;
import com.google.gson.JsonArray;
import com.google.gson.JsonElement;
import com.google.gson.JsonObject;
import com.google.gson.JsonParser;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/** JSON helpers spiders call (catvod Json surface, on shipped gson). */
public class Json {

    public static JsonElement parse(String json) {
        try {
            return JsonParser.parseString(json == null ? "" : json);
        } catch (Exception e) {
            return new JsonObject();
        }
    }

    public static JsonElement strict(String value) {
        return parse(value);
    }

    public static boolean isObj(String text) {
        return parse(text).isJsonObject();
    }

    public static boolean isArray(String text) {
        return parse(text).isJsonArray();
    }

    public static boolean isEmpty(JsonObject obj, String key) {
        return obj == null || !obj.has(key) || obj.get(key).isJsonNull();
    }

    public static String safeString(JsonObject obj, String key) {
        if (isEmpty(obj, key)) return "";
        JsonElement el = obj.get(key);
        return el.isJsonPrimitive() ? el.getAsString() : el.toString();
    }

    public static List<String> safeListString(JsonObject obj, String key) {
        List<String> out = new ArrayList<>();
        if (obj != null && obj.has(key) && obj.get(key).isJsonArray()) {
            for (JsonElement el : obj.getAsJsonArray(key)) {
                if (el.isJsonPrimitive()) out.add(el.getAsString());
            }
        }
        return out;
    }

    public static List<JsonElement> safeListElement(JsonObject obj, String key) {
        List<JsonElement> out = new ArrayList<>();
        if (obj != null && obj.has(key) && obj.get(key).isJsonArray()) {
            for (JsonElement el : obj.getAsJsonArray(key)) out.add(el);
        }
        return out;
    }

    public static JsonObject safeObject(JsonElement element) {
        return element != null && element.isJsonObject() ? element.getAsJsonObject() : new JsonObject();
    }

    public static String link(String name, JsonObject target) {
        return target == null ? "" : new Gson().toJson(target);
    }

    public static Map<String, String> toMap(String json) {
        return toMap(parse(json));
    }

    public static Map<String, String> toMap(JsonElement element) {
        Map<String, String> out = new LinkedHashMap<>();
        if (element != null && element.isJsonObject()) {
            for (Map.Entry<String, JsonElement> entry : element.getAsJsonObject().entrySet()) {
                JsonElement value = entry.getValue();
                out.put(entry.getKey(), value.isJsonPrimitive() ? value.getAsString() : value.toString());
            }
        }
        return out;
    }
}
