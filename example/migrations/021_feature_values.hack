namespace App\Migrations;
use namespace Hacklar;
function m_021_feature_values(Hacklar\Dialect $_dialect): vec<Hacklar\Sql> {
    return vec[
        Hacklar\Sql::raw(
            'ALTER TABLE lara_features ADD COLUMN contents MEDIUMTEXT',
        ),
    ];
}
