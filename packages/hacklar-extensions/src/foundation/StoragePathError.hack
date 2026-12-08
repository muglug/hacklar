namespace Hacklar;

// The application owns the root and its directories. Reject symlinks in parent paths.
final class StoragePathError extends \InvalidArgumentException {}
