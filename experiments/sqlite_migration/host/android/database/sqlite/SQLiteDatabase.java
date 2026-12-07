package android.database.sqlite;

import android.content.ContentValues;
import android.database.Cursor;
import org.sqlite.SQLiteErrorCode;

import java.io.Closeable;
import java.io.File;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Statement;
import java.util.Collections;

/** Routes the production bridge's small API surface to actual desktop SQLite using JDBC. */
public final class SQLiteDatabase implements Closeable {
    public static final int OPEN_READONLY = 1;
    public interface CursorFactory {}
    private final Connection connection;
    private boolean successful;
    public static final int HALTED_WITHOUT_CLEANUP = 73;
    public static boolean interruptAfterNextValue;
    public static boolean interruptAfterNextHistoryRow;
    public static boolean haltAfterNextValue;
    public static boolean haltAfterCommit;
    public static boolean corruptBeforeNextReopen;
    // SQLite's own page quota triggers SQLITE_FULL without filling the host disk.
    public static int writablePageLimit;
    public static int fullFailures;

    private SQLiteDatabase(String url) {
        try {
            connection = DriverManager.getConnection(url);
        } catch (SQLException e) {
            throw hostError(e);
        }
    }

    public static SQLiteDatabase openOrCreateDatabase(File file, CursorFactory factory) {
        final SQLiteDatabase database = new SQLiteDatabase("jdbc:sqlite:" + file);
        if (writablePageLimit > 0) {
            database.execSQL("PRAGMA max_page_count=" + writablePageLimit);
        }
        return database;
    }

    public static SQLiteDatabase openDatabase(String path, CursorFactory factory, int flags) {
        if (flags != OPEN_READONLY) throw new AssertionError("expected readonly reopen");
        final String url = "jdbc:sqlite:" + new File(path).toURI();
        if (corruptBeforeNextReopen) {
            corruptBeforeNextReopen = false;
            try (SQLiteDatabase other = new SQLiteDatabase(url)) {
                other.execSQL("UPDATE migration_value SET original=zeroblob(length(original))");
            }
        }
        return new SQLiteDatabase(url + "?mode=ro");
    }

    public void beginTransaction() {
        try {
            connection.setAutoCommit(false);
            successful = false;
        } catch (SQLException e) {
            throw hostError(e);
        }
    }

    public void setTransactionSuccessful() { successful = true; }

    public void endTransaction() {
        try {
            if (successful) {
                connection.commit();
                if (haltAfterCommit) Runtime.getRuntime().halt(HALTED_WITHOUT_CLEANUP);
            } else {
                connection.rollback();
            }
            connection.setAutoCommit(true);
        } catch (SQLException e) {
            throw hostError(e);
        }
    }

    public void execSQL(String sql) {
        try (Statement statement = connection.createStatement()) {
            statement.executeUpdate(sql);
        } catch (SQLException e) {
            throw hostError(e);
        }
    }

    public long insertOrThrow(String table, String ignored, ContentValues row) {
        String columns = String.join(",", row.data.keySet());
        String args = String.join(",", Collections.nCopies(row.data.size(), "?"));
        try (PreparedStatement stmt = connection.prepareStatement(
                "INSERT INTO " + table + "(" + columns + ") VALUES (" + args + ")")) {
            int index = 1;
            for (Object value : row.data.values()) stmt.setObject(index++, value);
            long inserted = stmt.executeUpdate();
            if ("shadow_history_row".equals(table) && interruptAfterNextHistoryRow) {
                interruptAfterNextHistoryRow = false;
                throw new IllegalStateException("simulated failure during history write");
            }
            if ("migration_value".equals(table) && haltAfterNextValue) {
                Runtime.getRuntime().halt(HALTED_WITHOUT_CLEANUP);
            }
            if ("migration_value".equals(table) && interruptAfterNextValue) {
                interruptAfterNextValue = false;
                throw new IllegalStateException("simulated failure during transaction");
            }
            return inserted;
        } catch (SQLException e) {
            throw hostError(e);
        }
    }

    public Cursor rawQuery(String sql, String[] values) {
        try {
            PreparedStatement stmt = connection.prepareStatement(sql);
            if (values != null) {
                for (int i = 0; i < values.length; i++) stmt.setString(i + 1, values[i]);
            }
            ResultSet rows = stmt.executeQuery();
            return new Cursor() {
                @Override public boolean moveToFirst() {
                    try { return rows.next(); } catch (SQLException e) { throw hostError(e); }
                }
                @Override public boolean moveToNext() {
                    try { return rows.next(); } catch (SQLException e) { throw hostError(e); }
                }
                @Override public String getString(int column) {
                    try { return rows.getString(column + 1); } catch (SQLException e) { throw hostError(e); }
                }
                @Override public int getInt(int column) {
                    try { return rows.getInt(column + 1); } catch (SQLException e) { throw hostError(e); }
                }
                @Override public long getLong(int column) {
                    try { return rows.getLong(column + 1); } catch (SQLException e) { throw hostError(e); }
                }
                @Override public byte[] getBlob(int column) {
                    try { return rows.getBytes(column + 1); } catch (SQLException e) { throw hostError(e); }
                }
                @Override public void close() {
                    try { stmt.close(); } catch (SQLException e) { throw hostError(e); }
                }
            };
        } catch (SQLException e) {
            throw hostError(e);
        }
    }

    @Override public void close() {
        try { connection.close(); } catch (SQLException e) { throw hostError(e); }
    }

    private static RuntimeException hostError(SQLException failure) {
        if (failure.getErrorCode() == SQLiteErrorCode.SQLITE_FULL.code) {
            fullFailures++;
            SQLiteFullException full = new SQLiteFullException();
            full.initCause(failure);
            return full;
        }
        return new IllegalStateException("host SQLite failure", failure);
    }
}
