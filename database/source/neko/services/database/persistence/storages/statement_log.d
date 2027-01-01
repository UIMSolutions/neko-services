module neko.services.database.persistence.storages.statement_log;

import neko.services.database.base;
import neko.services.database.domain;
import neko.services.database.ports;
import neko.services.database.persistence;

@safe:

/// Outgoing adapter: line-by-line instruction log in a file.
final class BlobStatementLog : IStatementLog {
    private string path;

    private IBlobStore blobs;

    /// `path`: key in `blobs` (default: the file system).
    this(string path, IBlobStore blobs = null) {
        this.path = path;
        this.blobs = blobs is null ? new FileBlobStore : blobs;
    }

    void append(string statement) {
        blobs.addText(path, escape(statement) ~ "
");
    }

    void appendAll(string[] statements) {
        blobs.addText(path, lines(statements));
    }

    string[] readAll() {
        string[] result;
        if (!blobs.exists(path))
            return result;
        // Zeilenende ist nur '\n': escape maskiert \r und \n in Anweisungen, ein Zeilenumbruch trennt also immer
        foreach (line; blobs.getText(path).splitter('\n'))
            if (line.length)
                result ~= unescape(line);
        return result;
    }

    void replaceAll(string[] statements) {
        blobs.putText(path, lines(statements));
    }
}

private string lines(string[] statements) {
    auto text = appender!string;
    foreach (s; statements) {
        text ~= escape(s);
        text ~= "
";
    }
    return text[];
}

private string escape(string s) {
    return s.replace("\\", "\\\\").replace("\n", "\\n").replace("\r", "\\r");
}

private string unescape(string s) {
    string r;
    for (size_t i = 0; i < s.length; ++i) {
        if (s[i] == '\\' && i + 1 < s.length) {
            ++i;
            if (s[i] == 'n')
                r ~= '\n';
            else if (s[i] == 'r')
                r ~= '\r';
            else
                r ~= s[i];
        } else
            r ~= s[i];
    }
    return r;
}
