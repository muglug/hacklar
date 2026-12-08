namespace Hacklar;

use namespace HH\Lib\{C, Regex, Vec};

type NotificationMessage = shape(
    'channel' => string,
    'to' => string,
    'subject' => string,
    'text' => string,
);

type NotificationContent = shape('subject' => string, 'text' => string);
type NotificationMail = shape(
    'message' => \Hacklar\MailMessage,
    ?'stored' => vec<\Hacklar\StoredMailAttachment>,
);
type NotificationMessages = shape(
    ?'mail' => \Hacklar\NotificationMail,
    ?'channels' => dict<string, \Hacklar\NotificationContent>,
);
type NotificationPlan<T> = shape(
    'recipients' => vec<T>,
    'routes' => (function(T): dict<string, string>),
    'messages' => (function(T): Awaitable<\Hacklar\NotificationMessages>),
);

type PreparedNotification = shape(
    'mail' => ?\Hacklar\NotificationMail,
    'channels' => vec<\Hacklar\NotificationMessage>,
);
