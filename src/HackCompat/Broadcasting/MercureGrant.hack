namespace HackCompat\Broadcasting;

use namespace HH\Lib\Vec;

/**
 * Symfony Mercure's Jwt\Grant: one entry of a token's
 * authorization_details claim. Topics match exactly; URL patterns match
 * with the URL Pattern syntax; the payload is what the hub reports for
 * the subscriber (a presence member's data).
 */
final class MercureGrant {
    const string ACTION_SUBSCRIBE = 'subscribe';
    const string ACTION_PUBLISH = 'publish';
    const string TYPE = 'https://mercure.rocks/authorization-detail';

    public function __construct(
        private vec<string> $actions,
        private vec<string> $topics,
        private vec<string> $urlPatterns = vec[],
        private mixed $payload = null,
    ) {}

    // The grant as an authorization_details entry.
    public function toDetail(): dict<string, mixed> {
        $detail = dict[
            'type' => self::TYPE,
            'actions' => $this->actions,
            'topics' => Vec\concat(
                Vec\map($this->topics, $topic ==> dict['match' => $topic]),
                Vec\map(
                    $this->urlPatterns,
                    $pattern ==> dict[
                        'match' => $pattern,
                        'match_type' => 'urlpattern',
                    ],
                ),
            ),
        ];
        if ($this->payload is nonnull) $detail['payload'] = $this->payload;
        return $detail;
    }
}
