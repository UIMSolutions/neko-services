# Local Maildir folder adapter

Run with Python 3 on a trusted, stable, read-only Maildir++ snapshot. Use a
separate export for each Workspace instance and an existing account.

```sh
python3 connectivity/maildir/folders.py /mnt/maildir lab alice
python3 -B -m unittest discover -s connectivity/maildir
```

Pass the successful JSON line as NEKO_MAIL_FOLDERS to Neko Workspace.
Configure NEKO_MAIL_INSTANCE independently as lab. Keep the output private.
The version 1 contract contains instance, owner, captured (Unix seconds),
inbox and optional sent, drafts and trash counts. Counts include regular
non-hidden files in cur and new, including messages marked for deletion.
Only .Sent, .Drafts and .Trash are recognized alongside the inbox.
The adapter never opens messages or connects to a server. It is not a
synchronizer. Refresh the snapshot and restart Workspace for new totals.
