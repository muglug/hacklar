<?php
// Development-only tokenizer for refreshing the pinned upstream API snapshot.
// The offline audit and CI consume the snapshot without requiring PHP.
$source = stream_get_contents(STDIN);
$result = [];
$offset = 0;
$line = 1;
$skipString = null;
foreach (token_get_all($source) as $token) {
    $kind = is_array($token) ? token_name($token[0]) : null;
    $text = is_array($token) ? $token[1] : $token;
    $start = $offset;
    $startLine = $line;
    $offset += strlen($text);
    $line += substr_count($text, "\n");
    if ($skipString !== null) {
        if (($skipString === 'heredoc' && $kind === 'T_END_HEREDOC') ||
            ($skipString === 'quote' && $kind === null && $text === '"')) {
            $skipString = null;
        }
        continue;
    }
    if ($kind === 'T_START_HEREDOC' || ($kind === null && $text === '"')) {
        $skipString = $kind === 'T_START_HEREDOC' ? 'heredoc' : 'quote';
        $result[] = ['"<interpolated string>"', $start, $startLine, 'string'];
        continue;
    }
    if ($kind === 'T_WHITESPACE' || $kind === 'T_COMMENT' || $kind === 'T_OPEN_TAG') {
        continue;
    }
    $result[] = [$text, $start, $startLine,
        $kind === 'T_DOC_COMMENT' ? 'doc' : ($kind === 'T_ATTRIBUTE' ? 'attribute' : '')];
}
echo json_encode($result, JSON_THROW_ON_ERROR);
