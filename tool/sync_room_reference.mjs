// Synchronize data-only Room defaults from the companion website repository.
// Run: node tool/sync_room_reference.mjs ../tsukuyomi-space
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import { createRequire } from 'node:module';
const root = path.resolve(process.argv[2] || '../tsukuyomi-space');
const read = p => fs.readFileSync(path.join(root, 'src/frontend', p), 'utf8');
const ctx = vm.createContext({fishAudio: createRequire(import.meta.url)(path.join(root, 'shared/fish-audio.cjs'))});
function moduleData(file) {
  vm.runInContext(read(file).replace(/import[\s\S]*?from\s+['"][^'"]+['"];?/g, '').replace(/export\s+(?=(?:const|function))/g, ''), ctx);
}
moduleData('constants/room/behaviorActionRegistry.js');
// Materialize before other modules declare their own parameter() helper.
vm.runInContext('const exportedBehaviorActions = BEHAVIOR_ACTION_DEFINITIONS.map(a=>({id:a.id,bodyPose:a.bodyPose,defaultDurationMs:a.defaultDurationMs,parameters:a.parameters?a.parameters({intensity:1,durationMs:a.defaultDurationMs,delayMs:0,side:a.defaultSide}):[]}))',ctx);
moduleData('constants/room/yachiyoExpressionPresetRegistry.js');
moduleData('constants/room/live2dManifest.js');
moduleData('constants/room/knowledgeEntries.js');
moduleData('constants/room/musicTracks.js');
moduleData('constants/room/yachiyoModelParameterRegistry.js');
moduleData('services/room/live2dTrackingFrameMapper.js');
// TTS_PRESETS spreads the one-click GPT-SoVITS defaults.
moduleData('services/room/oneclickTts.mjs');
function extract(file, begin, end) {
  const source=read(file), start=source.indexOf(begin), stop=source.indexOf(end,start);
  if(start<0||stop<0) throw new Error('Missing reference data in '+file);
  vm.runInContext(source.slice(start,stop),ctx,{timeout:1000,filename:file});
}
extract('composables/room/settings/useChatModelSettings.js','const LLM_PRESETS','const BEGINNER_LLM_PROVIDERS');
extract('composables/room/settings/useVoiceSettings.js','const MINIMAX_DEFAULT_VOICE_ID','const GPT_SOVITS_LANGUAGE_OPTIONS');
extract('services/room/roomPersona.mjs','function roomProtocolPrompt()','export function roomCharacterName');
ctx.fallbackRoomPersona = createRequire(import.meta.url)(path.join(root, 'shared/room-character.cjs')).corePrompt;
const result = vm.runInContext('JSON.stringify({chatPersona:fallbackRoomPersona(),chatProtocol:roomProtocolPrompt(),llmPresets:LLM_PRESETS,aliyunPresets:ALIYUN_LLM_PRESETS,mimoPresets:MIMO_LLM_PRESETS,ttsPresets:TTS_PRESETS,knowledge:DEFAULT_ROOM_KNOWLEDGE_ENTRIES,knowledgeVersion:ROOM_KNOWLEDGE_VERSION,legacyKnowledge:LEGACY_ROOM_KNOWLEDGE_ENTRIES,previousKnowledgeIds:PREVIOUS_ROOM_KNOWLEDGE_IDS,previousKnowledgeVersion:PREVIOUS_ROOM_KNOWLEDGE_VERSION,previousKnowledgeOverrides:PREVIOUS_ROOM_KNOWLEDGE_OVERRIDES,music:MUSIC_TRACKS,live2d:roomLive2DManifest,expressions:YACHIYO_EXPRESSION_PRESETS.map(p=>({...p,cubism:mapTrackingFrameToYachiyoCubismParameters(p.vts)})),actions:exportedBehaviorActions})', ctx);
const parsed = JSON.parse(result);
parsed.catalogProviders = createRequire(import.meta.url)(path.join(root, 'shared/model-catalog.cjs')).PROVIDERS;
parsed.dialogueBuiltinCard = createRequire(import.meta.url)(path.join(root, 'shared/room-chat-runtime.cjs')).exportBuiltinCard();
parsed.dialoguePolicy = JSON.parse(fs.readFileSync(path.join(root, 'shared/room-dialogue-policy.json'), 'utf8'));
fs.writeFileSync('lib/core/room_reference_data.dart', "// Generated from the website. Run tool/sync_room_reference.mjs to update.\nconst roomReferenceJson =\n    r'''" + JSON.stringify(parsed) + "''';\n");
console.log('Room presets, knowledge, music and Live2D manifests synchronized.');
