namespace Illuminate\Validation;

use namespace HH\Lib\{Regex, Str};

/**
 * Laravel's FakeDnsGetRecordWrapper: the DNS lookup of the email and
 * active_url rules while Validator::fakeDnsLookups() is on. Laravel's
 * extends egulias' DNSGetRecordWrapper, which is not ported, and returns
 * one A record for any host; here a host that is not a valid DNS name, or
 * is an IP address, has no records, as a real lookup finds none.
 */
final class FakeDnsGetRecordWrapper {
    public function getRecords(
        string $host,
        /* HAKANA_IGNORE[UnusedParameter] Laravel signature. */
        int $type,
    ): vec<dict<string, arraykey>> {
        $host = Str\trim_right($host, '.');
        if (
            !Regex\matches(
                $host,
                re"/^(?=.{1,253}$)([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?)(\.[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?)*$/i",
            ) ||
            \filter_var($host, \FILTER_VALIDATE_IP) !== false
        ) return vec[];
        return vec[dict[
            'host' => $host,
            'class' => 'IN',
            'ttl' => 60,
            'type' => 'A',
            'ip' => '127.0.0.1',
        ]];
    }
}
