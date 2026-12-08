namespace HackCompat\Broadcasting;

// Symfony Mercure's RuntimeException: the hub rejected an update. The code
// is the HTTP status.
final class MercureException extends \RuntimeException {}
