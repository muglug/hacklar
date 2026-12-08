namespace Hacklar;

use namespace HH\Lib\{C, Regex, Vec};

type NotificationMessage = shape(
    'channel' => string,
    'to' => string,
    'subject' => string,
    'text' => string,
);

type NotificationContent = shape('subject' => string, 'text' => string);
type NotificationMessages = shape(
    // The mailable sent to the recipient's mail route.
    ?'mail' => \Illuminate\Mail\Mailable,
    ?'channels' => dict<string, \Hacklar\NotificationContent>,
);
type NotificationPlan<T> = shape(
    'recipients' => vec<T>,
    'routes' => (function(T): dict<string, string>),
    'messages' => (function(T): Awaitable<\Hacklar\NotificationMessages>),
);

type PreparedNotification = shape(
    'mail' => ?\Illuminate\Mail\Mailable,
    'channels' => vec<\Hacklar\NotificationMessage>,
);
