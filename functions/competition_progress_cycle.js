function activeProgressCycleId(competition, competitionId) {
  return competition.cycleId || competitionId;
}

function acceptsCyclelessProgress(competition, competitionId) {
  return activeProgressCycleId(competition, competitionId) === competitionId &&
    (competition.cycleNumber == null || competition.cycleNumber === 1);
}

function classifyProgressCycle(competition, competitionId, progress) {
  const cycleId = progress.cycleId;
  if (cycleId == null || cycleId === '') {
    return acceptsCyclelessProgress(competition, competitionId) ? 'current' : 'ambiguous';
  }
  if (typeof cycleId !== 'string' || cycleId.trim() !== cycleId || cycleId.includes('/')) {
    return 'ambiguous';
  }
  return cycleId === activeProgressCycleId(competition, competitionId) ? 'current' : 'prior';
}

const ambiguousCycleDetails = { reason: 'ambiguous_progress_cycle' };

module.exports = {
  activeProgressCycleId,
  acceptsCyclelessProgress,
  classifyProgressCycle,
  ambiguousCycleDetails,
};
