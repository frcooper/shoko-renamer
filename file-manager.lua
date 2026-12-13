function filemanager_current_version()
  return "v0.2.5"
end

function sanitize_filename(str)
  str = tostring(str or "")
  -- Replace entities and separators
  str = str:gsub("&", " and ")
  str = str:gsub(":%s*", " - ")                   -- normalize any colon to " - "
  -- Remove/replace Windows-invalid and control chars: \ / : * ? " < > | and control chars
  str = str:gsub("[%c%z<>:\"/\\|%?%*]+", "-")
  -- Collapse repeated separators but preserve spaced hyphen separators
  -- Collapse runs within each class first
  str = str:gsub("%s+", " ")
  str = str:gsub("_+", "_")
  str = str:gsub("%.+", ".")
  str = str:gsub("%-+", "-")
  -- Normalize only hyphens that already have spaces around to a single " - "
  str = str:gsub("%s+%-%s+", " - ")
  -- Trim leading/trailing separators, spaces, and dots
  str = str:gsub("^[%s%._%-]+", ""):gsub("[%s%._%-]+$", "")
  return str
end

function is_in_list(str, list)
  local str_lower = str:lower()
  for _, v in ipairs(list) do
    if str_lower:sub(1, #v:lower()) == v:lower() then
      return true
    end
  end
  return false
end

-- Determine if this file should be treated as a single, complete movie file
-- Criteria:
--  - Anime type is Movie
--  - The file is linked to exactly one episode
--  - The episode name explicitly indicates a complete movie (starts with "Complete Movie")
local function is_single_file_complete_movie()
  if anime.type ~= AnimeType.Movie then return false end
  local linkedEpisodeCount = (type(episodes) == "table") and #episodes or 0
  if linkedEpisodeCount ~= 1 then return false end
  local name = ""
  if episode and episode.getname then
    name = episode:getname(Language.English) or ""
  end
  return name:find("^Complete Movie") ~= nil
end

-- Should we treat this file like an "episode" even if the anime type is Movie?
-- We do so unless it is a single, complete movie file as defined above.
local function should_treat_as_episode()
  if anime.type ~= AnimeType.Movie then return true end
  return not is_single_file_complete_movie()
end

function is_hentai(a_name)
    local hentai = anime.restricted
    -- this function is a hack because it is totally arbitrary
    -- there are some titles that we choose to override the anidb classification
    local hentai_titles = {
        "Aesthetica of a Rogue Hero",
        "Apocalypse Zero",
        "Bikini Warriors",
        "Cream Lemon",
        "Eiken",
        "Harem in the Labyrinth of Another World",
        "High School D",
        "Immoral Guild",
        "Interspecies Reviewers",
        "Kodomo no Jikan",
        "Lemon Angel",
        "Lemon Cream",
        "Midori",
        "Mother of the Goddess' Dormitory",
        "Nukitashi The Animation",
        "Queen's Blade",
        "School Days",
        "Shimoneta: A Boring World Where the Concept of Dirty Jokes Doesn't Exist",
        "The Qwaser of Stigmata",
        "Violence Jack",
        "Wicked City",
    }
    if is_in_list(a_name, hentai_titles) then
        hentai = true
        log("[INFO] Overriding hentai classification for title: " .. a_name)
    end
    return hentai
end

local maxnamelen = 77
local spacechar = " "

local animename = anime:getname(Language.English) or anime.preferredname

local episodename = ""
local engepname = episode:getname(Language.English) or ""
local episodenumber = ""

-- If this should be treated as an episode (including multi-part movies), add episode number/name
if should_treat_as_episode() then
  local fileversion = ""
  if (file.anidb and file.anidb.version > 1) then
    fileversion = "v" .. file.anidb.version
  end
  -- Padding previously used total episode count with a minimum of 2 digits.
  -- Remove zero padding entirely by forcing padding to 1 digit.
  local epnumpadding = 1
  -- Add prefix for non-regular episode types
  local epprefix = ""
  if episode and episode.type and episode.type ~= EpisodeType.Episode then
    if episode.type == EpisodeType.Credits then
      epprefix = "C"
    elseif episode.type == EpisodeType.Special then
      epprefix = "S"
    elseif episode.type == EpisodeType.Trailer then
      epprefix = "T"
    else
      epprefix = "X"
    end
  end
  -- episode_numbers() already prefixes each number by type (S, C, T, P, O).
  -- Only c/s/t/x are valid here, so map Parody (P) and Other (O) to X in place
  -- rather than prepending a second prefix (which produced "XP1"/"XO1").
  local epnum_raw = episode_numbers(epnumpadding)
  if epnum_raw:match("^[cCsStTxXpPoO]%d") then
    episodenumber = epnum_raw:gsub("%f[%w][pPoO](%d)", "X%1") .. fileversion
  else
    episodenumber = epprefix .. epnum_raw .. fileversion
  end

  -- If this file is associated with a single episode and the episode doesn't have a generic name, then add the episode name
  if #episodes == 1 and not engepname:find("^Episode") and not engepname:find("^OVA") then
    episodename = engepname
  end
end

local res, codec, bitdepth = "", "", ""
if file.media and file.media.video then
  res = file.media.video.res or ""
  codec = file.media.video.codec or ""
  if file.media.video.bitdepth and file.media.video.bitdepth ~= 8 then
    bitdepth = file.media.video.bitdepth .. "bit"
  end
end

-- Actual file audio tracks (used for DUB/DUAL/MULTI tagging to preserve order/count)
local audioTracks = {}
if file.media and file.media.audio then
  audioTracks = file.media.audio
end

local source = ""
if file.anidb then
  source = file.anidb.source or ""
end

local movie_info = "(" .. table.concat({ res, codec, bitdepth, source }, " "):cleanspaces(spacechar) .. ")"
local ep_info = "(" .. table.concat({ res, codec }, " "):cleanspaces(spacechar) .. ")"

-- Canonicalize a language identifier so that the MediaInfo track language string
-- (e.g. "Japanese", "ja", "jpn") and the Shoko Language enum (e.g. Language.Japanese,
-- Language.ChineseSimplified) can be compared reliably.
local lang_aliases = {
  ja = "japanese", jpn = "japanese", japanese = "japanese",
  ko = "korean", kor = "korean", korean = "korean",
  zh = "chinese", zho = "chinese", chi = "chinese", cmn = "chinese", yue = "chinese",
  chinese = "chinese", chinesesimplified = "chinese", chinesetraditional = "chinese",
  mandarin = "chinese", cantonese = "chinese",
}
local function canonical_lang(lang)
  if lang == nil then return nil end
  local key = tostring(lang):lower():gsub("[^%a]", "")
  if key == "" then return nil end
  return lang_aliases[key] or key
end

-- Determine native language from AniDB titles (UDP ANIME titles proxy via Shoko API)
local function get_native_language_from_anidb()
  local candidates = {
    Language.Japanese,
    Language.Korean,
    Language.Chinese,
    Language.ChineseSimplified,
    Language.ChineseTraditional,
  }
  for _, lang in ipairs(candidates) do
    local title = anime:getname(lang)
    if title and title ~= "" then
      return canonical_lang(lang)
    end
  end
  -- Fallback
  return canonical_lang(Language.Japanese)
end

-- DUB/DUAL/MULTI logic based on track count and first track language vs AniDB native language
local langtag = ""
local audioTrackCount = #audioTracks
if audioTrackCount == 2 then
  local firstAudioLang = canonical_lang(audioTracks[1] and audioTracks[1].language or nil)
  local nativeLang = get_native_language_from_anidb()
  if firstAudioLang ~= nil and nativeLang ~= nil and firstAudioLang == nativeLang then
    langtag = "[DUAL]"
  else
    langtag = "[DUB]"
  end
elseif audioTrackCount >= 3 then
  langtag = "[MULTI]"
end

local centag = ""
if file.anidb then
  if file.anidb.censored then
    centag = "[CEN]"
  end
end

local group = ""
if file.anidb then
  if file.anidb.releasegroup then
    local rg = file.anidb.releasegroup
    -- "" is truthy in Lua, so fall back to the full name when shortname is empty
    local rgname = (rg.shortname ~= nil and rg.shortname ~= "") and rg.shortname or rg.name
    if rgname ~= nil and rgname ~= "" then
      group = "[" .. rgname .. "]"
    end
  end
end

local fileinfo = ""
local namelist = ""

if is_single_file_complete_movie() then
  namelist = {
    animename:truncate(maxnamelen + 1, "."),
    movie_info,
    langtag,
    centag,
    group
  }

  if is_hentai(animename) then
    destination = "Hentai Movies"
  else
    destination = "Anime Movies"
  end

else
  namelist = {
    episodenumber,
    episodename:truncate(maxnamelen + 1, "."),
    ep_info,
    langtag,
    centag,
    group
  }

  if is_hentai(animename) then
    destination = "Hentai"
  else
    destination = "Anime"
  end

end

subfolder = sanitize_filename(animename)
filename = sanitize_filename(table.concat(namelist, " "):cleanspaces(spacechar))
