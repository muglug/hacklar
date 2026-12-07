namespace Laravel\Slack;

use namespace HH\Lib\{C, Str, Vec};

function md(string $text): \Laravel\Slack\Markdown {
    return new \Laravel\Slack\Markdown($text);
}

// Escapes &, < and > so the text displays literally.
function escape(string $text): \Laravel\Slack\Markdown {
    return new \Laravel\Slack\Markdown(\Laravel\Slack\_Private\escape($text));
}

// Joins Markdown values without escaping them.
function concat(\Laravel\Slack\Markdown ...$parts): \Laravel\Slack\Markdown {
    return new \Laravel\Slack\Markdown(
        Str\join(Vec\map($parts, $part ==> $part->text), ''),
    );
}

// Formats with %s, %d and %%. Markdown arguments are inserted as written and
// every other argument is escaped.
function markdownf(string $format, mixed ...$args): \Laravel\Slack\Markdown {
    $out = '';
    $next = 0;
    $length = Str\length($format);
    for ($i = 0; $i < $length; $i++) {
        $char = $format[$i];
        if ($char !== '%') {
            $out .= $char;
            continue;
        }
        $verb = $i + 1 < $length ? $format[$i + 1] : '';
        $i++;
        if ($verb === '%') {
            $out .= '%';
            continue;
        }
        invariant(
            $verb === 's' || $verb === 'd',
            'slack: markdownf supports %%s, %%d and %%%%',
        );
        invariant(
            $next < C\count($args),
            'slack: markdownf needs an argument for each verb',
        );
        $arg = $args[$next];
        $next++;
        if ($verb === 'd') {
            invariant($arg is int, 'slack: %%d needs an int');
            $out .= (string)$arg;
        } else if ($arg is \Laravel\Slack\Markdown) {
            $out .= $arg->text;
        } else if ($arg is string) {
            $out .= \Laravel\Slack\_Private\escape($arg);
        } else if ($arg is int || $arg is float) {
            $out .= (string)$arg;
        } else if ($arg is bool) {
            $out .= $arg ? 'true' : 'false';
        } else {
            invariant_violation(
                'slack: %%s needs a string, number or Markdown',
            );
        }
    }
    invariant(
        $next === C\count($args),
        'slack: markdownf received more arguments than verbs',
    );
    return new \Laravel\Slack\Markdown($out);
}

// Mentions a user by ID, so Slack notifies them.
function mention(string $userID): \Laravel\Slack\Markdown {
    return new \Laravel\Slack\Markdown(
        '<@'.\Laravel\Slack\_Private\link_part($userID).'>',
    );
}

function link(string $url, string $label): \Laravel\Slack\Markdown {
    return new \Laravel\Slack\Markdown(
        '<'.
        \Laravel\Slack\_Private\link_part($url).
        '|'.
        \Laravel\Slack\_Private\escape($label).
        '>',
    );
}

// Shows a Unix timestamp in each reader's own timezone, with a UTC fallback.
function date(int $seconds): \Laravel\Slack\Markdown {
    return new \Laravel\Slack\Markdown(
        '<!date^'.
        $seconds.
        '^{date_short_pretty} at {time}|'.
        \gmdate('Y-m-d H:i', $seconds).
        ' UTC>',
    );
}
