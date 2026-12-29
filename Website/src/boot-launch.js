// LAUNCH is written by build.py from launch.ini. No sample league data goes into this build: the
// phone shows one captioned sample player and an empty schedule.
startPhone({ seasonName: 'Season 1', placeFor: () => 6, players: 18, nights: [] });
startCalculator();
startJoinForm({ mode: LAUNCH.waitlistEndpoint ? 'open' : 'closed', endpoint: LAUNCH.waitlistEndpoint });
startRouter({ schedule: 'season', leaderboard: 'season' }); // both open with the first season
