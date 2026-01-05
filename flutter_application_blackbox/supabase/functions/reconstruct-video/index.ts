// @ts-ignore - Deno imports
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'

/**
 * Supabase Edge Function pour reconstruire une vidéo MP4 à partir des frames
 * 
 * Usage:
 *   POST /functions/v1/reconstruct-video
 *   Body: { "session_id": "session_1764846028592", "device_id": "AP3A.240905.015.A2" }
 * 
 * Note: Cette fonction nécessite FFmpeg. Pour une Edge Function Deno, nous utilisons
 * une approche simplifiée qui télécharge les frames et génère un manifeste.
 * Pour la reconstruction réelle, vous devrez utiliser un service externe comme:
 *   - AWS Lambda avec FFmpeg layer
 *   - Cloud Run avec FFmpeg dans le container
 *   - Service dédié de traitement vidéo
 */

Deno.serve(async (req: Request) => {
  try {
    // Vérifier la méthode
    if (req.method !== 'POST') {
      return new Response(
        JSON.stringify({ error: 'Method not allowed' }),
        { status: 405, headers: { 'Content-Type': 'application/json' } }
      )
    }

    // Parser le body
    const { session_id, device_id } = await req.json()

    if (!session_id || !device_id) {
      return new Response(
        JSON.stringify({ error: 'Missing session_id or device_id' }),
        { status: 400, headers: { 'Content-Type': 'application/json' } }
      )
    }

    // Initialiser Supabase client
    const supabaseUrl = Deno.env.get('SUPABASE_URL')!
    const supabaseKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!
    const supabase = createClient(supabaseUrl, supabaseKey)

    // Récupérer les métadonnées de la session depuis la BDD
    const { data: frames, error: framesError } = await supabase
      .from('frames')
      .select('id, frame_number, storage_path, width, height, timestamp')
      .eq('session_id', session_id)
      .eq('device_id', device_id)
      .not('storage_path', 'is', null)
      .order('frame_number', { ascending: true })

    if (framesError) {
      throw new Error(`Failed to fetch frames: ${framesError.message}`)
    }

    if (!frames || frames.length === 0) {
      return new Response(
        JSON.stringify({ error: 'No frames found for this session' }),
        { status: 404, headers: { 'Content-Type': 'application/json' } }
      )
    }

    console.log(`Found ${frames.length} frames for session ${session_id}`)

    // Générer les URLs signées pour chaque frame
    const frameUrls = await Promise.all(
      frames.map(async (frame: any) => {
        const { data } = await supabase.storage
          .from('frames')
          .createSignedUrl(frame.storage_path, 3600) // 1 heure

        return {
          frame_number: frame.frame_number,
          url: data?.signedUrl || '',
          timestamp: frame.timestamp,
        }
      })
    )

    // Calculer la durée de la vidéo
    const firstTimestamp = new Date(frames[0].timestamp).getTime()
    const lastTimestamp = new Date(frames[frames.length - 1].timestamp).getTime()
    const durationSeconds = Math.max((lastTimestamp - firstTimestamp) / 1000, 0.1)

    // Pour l'instant, retourner les informations nécessaires pour reconstruire la vidéo
    // Un service externe (Lambda, Cloud Run, etc.) utilisera ces URLs pour télécharger
    // les frames et les assembler avec FFmpeg
    const videoManifest = {
      session_id,
      device_id,
      frame_count: frames.length,
      duration_seconds: durationSeconds,
      width: frames[0].width,
      height: frames[0].height,
      fps: frames.length / Math.max(durationSeconds, 1),
      frames: frameUrls,
      ffmpeg_command: generateFFmpegCommand(frameUrls, session_id),
    }

    // Créer l'entrée vidéo dans la BDD
    const { data: video, error: videoError } = await supabase
      .from('videos')
      .insert({
        session_id,
        device_id,
        video_path: `videos/${session_id}.mp4`,
        duration_seconds: durationSeconds,
        frame_count: frames.length,
        first_frame_id: frames[0].id,
        last_frame_id: frames[frames.length - 1].id,
      })
      .select()
      .single()

    if (videoError) {
      throw new Error(`Failed to create video entry: ${videoError.message}`)
    }

    // Mettre à jour les frames avec le video_id
    await supabase
      .from('frames')
      .update({ video_id: video.id })
      .eq('session_id', session_id)
      .eq('device_id', device_id)

    return new Response(
      JSON.stringify({
        success: true,
        message: 'Video manifest generated. Use external service to reconstruct.',
        video_id: video.id,
        manifest: videoManifest,
      }),
      { status: 200, headers: { 'Content-Type': 'application/json' } }
    )

  } catch (error) {
    console.error('Error:', error)
    const errorMessage = error instanceof Error ? error.message : 'Unknown error'
    return new Response(
      JSON.stringify({ error: errorMessage }),
      { status: 500, headers: { 'Content-Type': 'application/json' } }
    )
  }
})

/**
 * Génère la commande FFmpeg pour reconstruire la vidéo
 */
function generateFFmpegCommand(frameUrls: any[], sessionId: string): string {
  // Exemple de commande FFmpeg (à exécuter sur un serveur avec FFmpeg installé)
  // 1. Télécharger toutes les frames
  // 2. Les renommer en séquence (frame_00001.jpg, frame_00002.jpg, etc.)
  // 3. Exécuter FFmpeg:
  
  const fps = Math.min(frameUrls.length / 10, 30) // Max 30 FPS
  
  return `
# 1. Télécharger les frames
${frameUrls.map((f, i) => 
  `curl -o frame_${String(i + 1).padStart(5, '0')}.jpg "${f.url}"`
).join('\n')}

# 2. Créer la vidéo avec FFmpeg
ffmpeg -framerate ${fps.toFixed(2)} \\
  -i frame_%05d.jpg \\
  -c:v libx264 \\
  -pix_fmt yuv420p \\
  -preset medium \\
  -crf 23 \\
  ${sessionId}.mp4

# 3. Uploader vers Supabase Storage
# supabase storage upload videos/${sessionId}.mp4 ${sessionId}.mp4
  `.trim()
}

/* EXEMPLE D'UTILISATION AVEC CURL:

curl -X POST https://YOUR_PROJECT.supabase.co/functions/v1/reconstruct-video \\
  -H "Content-Type: application/json" \\
  -H "Authorization: Bearer YOUR_ANON_KEY" \\
  -d '{
    "session_id": "session_1764846028592",
    "device_id": "AP3A.240905.015.A2"
  }'

*/
