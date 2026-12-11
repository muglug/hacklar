namespace HackCompat\Http;

// Symfony's HttpFoundation FileException, which Laravel's File and
// UploadedFile throw when a file cannot be moved; Symfony's subclasses for
// each upload error are this one class, with Symfony's messages.
final class FileException extends \RuntimeException {}
