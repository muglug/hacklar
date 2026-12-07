# Encryption

## Application keys

`key:generate` prints a fresh key for the configured `APP_CIPHER`. Store it as `APP_KEY`. Resolve `Encrypter` from application services for binary-safe encryption and authenticated decryption. The default is AES-256-CBC with HMAC-SHA256. AES-128-CBC, AES-128-GCM, and AES-256-GCM also support Laravel's ciphertext envelope. On rotation, list earlier keys in `APP_PREVIOUS_KEYS`, separated by commas. New writes use the current key. Keep the cipher the same while rotating keys.

To configure encryption through the application, bind `Hacklar\EncryptionConfig` in `withServices()` and register `Illuminate\Encryption\EncryptionServiceProvider`. Use `EncryptionConfig::fromEnvironment()` to read app keys from the environment. The provider resolves the concrete encrypter and both encryption contracts to the same instance.

## Encrypted model columns

Generated models can encrypt individual text columns. In the schema JSON, declare `"encrypted": {"contents": "string", "labels": "list", "metadata": "object"}`. Inserts, bulk inserts, upserts, and filtered updates encrypt values before writing. Row reads, projections, and plucks decrypt them. SQL NULL stays NULL. Size the physical column for the encoded ciphertext and backfill existing plaintext before enabling encryption. Use ordinary indexed columns for predicates, searches, and joins. After changing the current key, call the model's `rotateEncryption($db, ...$primaryKey)` for each row while the previous keys are configured. It locks the row and rewrites only values encrypted with an earlier key.

## Other encrypted data

Sessions, cookies, disks and queued mail can also be encrypted with `APP_KEY`; see [Sessions and cookies](sessions.md), [File storage](storage.md#encrypted-disks) and [Mail and notifications](mail-and-notifications.md).

[Back to the documentation index](README.md)
