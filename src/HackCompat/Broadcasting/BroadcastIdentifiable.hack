namespace HackCompat\Broadcasting;

/**
 * Laravel's optional getAuthIdentifierForBroadcasting(): the user ID a
 * presence channel reports. Without it, an Authenticatable user reports
 * getAuthIdentifier().
 */
interface BroadcastIdentifiable {
    public function getAuthIdentifierForBroadcasting(): string;
}
