namespace Hacklar;

use namespace HH\Lib\{C, Dict, Regex, SecureRandom, Str};

type MailAttachment = shape(
    'name' => string,
    'bytes' => string,
    'type' => string,
    ?'cid' => string,
);

case type ResendTemplateValue = string | int | float;
type ResendTemplate = shape(
    'id' => string,
    ?'variables' => dict<string, \Hacklar\ResendTemplateValue>,
);

type MailMessage = shape(
    'to' => vec<string>,
    'subject' => string,
    'text' => string,
    ?'from' => string,
    ?'html' => string,
    ?'cc' => vec<string>,
    ?'bcc' => vec<string>,
    ?'reply_to' => vec<string>,
    ?'attachments' => vec<\Hacklar\MailAttachment>,
    ?'headers' => dict<string, string>,
    ?'tags' => dict<string, string>,
    ?'resend_template' => \Hacklar\ResendTemplate,
);
