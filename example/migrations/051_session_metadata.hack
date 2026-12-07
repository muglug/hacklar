namespace App\Migrations;

use namespace Hacklar;

// The indexes Laravel's sessions migration adds.
function m_051_session_metadata(Hacklar\Dialect $_dialect): vec<Hacklar\Sql> {
    return vec[
        Hacklar\Sql::raw(
            'CREATE INDEX lara_session_data_user_id_index ON lara_session_data (user_id)',
        ),
        Hacklar\Sql::raw(
            'CREATE INDEX lara_session_data_last_activity_index ON lara_session_data (last_activity)',
        ),
    ];
}
