namespace HackCompat\Broadcasting;

// The Pusher SDK's ApiErrorException: the HTTP API rejected a request. The
// code is the HTTP status.
final class PusherApiErrorException extends \RuntimeException {}
