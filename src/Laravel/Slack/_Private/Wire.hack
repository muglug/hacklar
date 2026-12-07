namespace Laravel\Slack\_Private;

use namespace HH\Lib\Str;

function escape(string $text): string {
    return Str\replace_every(
        $text,
        dict['&' => '&amp;', '<' => '&lt;', '>' => '&gt;'],
    );
}

function link_part(string $value): string {
    return Str\replace_every(
        $value,
        dict['|' => '%7C', '<' => '%3C', '>' => '%3E'],
    );
}

function plain(string $text): dict<string, mixed> {
    return dict['type' => 'plain_text', 'text' => $text];
}

function mrkdwn(\Laravel\Slack\Markdown $text): dict<string, mixed> {
    return dict['type' => 'mrkdwn', 'text' => $text->text];
}

function json(mixed $value): string {
    $error = null;
    $json = \json_encode_with_error(
        $value,
        inout $error,
        \JSON_UNESCAPED_SLASHES | \JSON_UNESCAPED_UNICODE,
    );
    invariant(
        $error is null && $json is string,
        'slack: the value cannot be encoded as JSON',
    );
    return $json;
}

function characters(string $text): int {
    return (int)\mb_strlen($text, 'UTF-8');
}

function thousands(int $n): string {
    $digits = (string)$n;
    $grouped = '';
    $length = Str\length($digits);
    for ($i = 0; $i < $length; $i++) {
        if ($i > 0 && ($length - $i) % 3 === 0) $grouped .= ',';
        $grouped .= $digits[$i];
    }
    return $grouped;
}

function decode(string $json): mixed {
    return \json_decode($json, true, 512, \JSON_FB_HACK_ARRAYS);
}
