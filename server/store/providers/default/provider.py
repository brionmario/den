"""The default provider: gets a title that isn't on this computer. It is only a start, and finds nothing yet.

Copy this folder into custom/, beside it, under a new name, fill in process() and download(), and choose it on the admin page under Library, Movie store.
An image.png (or .jpg, .webp) in the folder is shown on its card. Your copy stays out of git, so your endpoint and its
key can be in it.
"""

# HOW TO WRITE A PROVIDER, for a person or a coding agent
#
# Know these about the store first, and ask the owner for what is missing:
#   - its address, and how to search it: the method, the parameters, an example request and its response
#   - how to download a result: which field has the link, and any headers
#   - its key, if it has one. Never print it or put it in an error.
#
# Work in a copy of this folder, server/store/providers/custom/<my_store>/, and change nothing outside it.
# server/den_provider.py is what runs it.
#
#   1. Keep run() as it is. Fill in process(), which finds the title, and download(), which gets it. process() gives back:
#        a dict          the one that clearly matches. download() gets it, and Den saves it.
#        a list of them  several match, and it isn't clear which to take: see CHOICES below. Nothing is downloaded.
#        None            the store doesn't have it. Den looks again later.
#      What `ask` holds is described there.
#   2. Search the store, page by page, until a result matches: on the ID if the store has it, otherwise on the title and
#      the year. Never guess. Return None when nothing matches.
#   3. When several match, follow what the owner chose on the admin page. For each film or episode: leave out any larger
#      than ask["size_max"], then prefer a size from ask["size_from"] to ask["size_to"], then ask["format"]. Those last
#      three are only preferences, so take the closest rather than nothing. Check the size before downloading: Den won't
#      save one over the maximum. Each is None when the owner has no preference. Sizes are in bytes.
#   4. In download(), save into ask["work"], in chunks rather than all in memory, and return the path of the file or folder. Den
#      names it after the title and saves it in the shared folder, so don't write there.
#   5. For a series, put every episode in one folder, named like S01E02, and return the folder.
#   6. Keep the video's real extension, such as .mkv or .mp4. Subtitles go beside the video, with the same name.
#   7. Print each step, and how far the download is. See LOGS below.
#   8. Give every request a timeout. Let errors raise: Den shows their type and line, and asks again later.
#   9. Several of these can run at once, each for another title. Keep every temporary file in ask["work"], which is this
#      run's own, and use no fixed port, session or settings file that two would share.
#  10. Keep it working on Python 3.9, and use Python's standard library where it is enough. For anything else, see below.
#
# CHOICES
#
# When several fit equally well, or none fits what the owner prefers, let whoever asked decide. Return a list from
# process(), best first and 20 at most, without downloading anything:
#
#   return [{"id": "8841", "name": "Metropolis, restored, 1080p, MKV", "size": 4200000000}, ...]
#
#   - "name" is what they see. Say what sets it apart, in plain words, without the store's address. "size" is in bytes;
#     leave it out if the store doesn't say. Den leaves out those over the maximum.
#   - When nothing matches exactly, the list can have what comes closest: another movie, or a show. What is picked is
#     then saved under its own name, not that of the title asked for. Say so with "exact": False, and what it is with "title",
#     "year" and "category" ("movie" or "series"). "exact": True says it is the title asked for. Without "exact", Den
#     goes by the name: "Dune (2021), 1080p" is Dune, and "Dune Part Two (2024)" and "Dune S01" aren't.
#     A name with no year, such as "Large" or "Arrival, 1080p", says too little: then the downloaded file's name decides.
#   - For several episodes, "episodes" is how many: the maximum size is for each. Whatever is picked, its files settle
#     whether it is a movie or a show.
#   - Den asks them, or the owner on the admin page, and then runs this again with ask["choice"] set to the "id" they
#     picked. Look at it first: return that one's dict, without asking again. Only when the store no longer has it, search
#     afresh. It stays set when a download fails, so the same one is tried again. "id" isn't shown, so it can be whatever
#     finds the file again.
#   - Ask only when it matters: a clear best match shouldn't need an answer.
#
# LOGS
#
# What a provider prints is shown on the admin page under Logs, beside the title, as it happens. Use print(), not a file:
#
#   print("Asking the store.")                 a step, in plain words
#   print("Page 2: 20 results, none match.")   what came back
#   print("Downloading, 1.4 GB.")              what it chose
#   print("42%")                               how far it is: moves the progress bar, and takes the last percentage's place
#
#   - Say why before returning None. The last line printed is also shown beside the title under Requests.
#   - Print a percentage only for how far the download is, and at most once a second. Any "%" in a line moves the bar.
#   - Leave out the title: the page shows it already, and one can have a "%" in it.
#   - Print less than 300 lines for a title, percentages aside: past that, the oldest are cleared. Each is cut at 300
#     characters. One line for how many results came back says more than a line for each.
#   - Never print the key, a header, a whole address or a whole response. Den takes out the keys and addresses it
#     recognises, but not all of them, and the page is open to the home network.
#   - Den adds when it starts, when it is done and what went wrong, so there is no need to print those.
#
# If it needs packages, list them in the requirements.txt beside this file, one a line, with a version. Then install them:
#
#   python3 server/den_provider.py --install <my_store>
#
# They go in a packages folder in the provider's own, so `import` finds them and other providers aren't affected. Run it
# again after changing the list, or after a new version of Python. Share the list with the provider, not the packages.
# A program, such as ffmpeg, can't be listed: say at the top of the file how to get it, and look for it with shutil.which().
#
# Try it from the project's folder, with a title the store has:
#
#   mkdir -p /tmp/den-test
#   DEN_TITLE="Metropolis" DEN_YEAR=1927 DEN_KIND=movie DEN_ID=tt0017136 DEN_FOLDER=/tmp/den-test python3 server/den_provider.py <my_store>
#   echo $?
#
# To try the owner's choices too, add DEN_FORMAT=mkv, and DEN_SIZE_FROM, DEN_SIZE_TO and DEN_SIZE_MOST in bytes.
#
# 0: saved, so check that the file in /tmp/den-test plays. 75: the store doesn't have it. 1: it failed, and says why.
# Try a title the store doesn't have too: that has to end with 75. What it prints is what Logs will show, so read that too.


def run(ask, save):
    found = process(ask)
    if isinstance(found, list):
        return found  # Den asks which one, and runs this again.
    if found:
        path = download(ask, found)
        print("Saving it in the shared folder.")
        save(path)  # Names it after the title and puts it in the shared folder.


def process(ask):
    """Finds the title, without downloading it. Gives back a dict for the one that matches, a list of them to choose from
    (see CHOICES above), or None when there is none. Each is like this, with anything else download() needs:

    {"id": "8841", "name": "Metropolis, restored, 1080p, MKV", "size": 4200000000}

    ask["query"]     the title, such as "Metropolis"
    ask["category"]  "movie" or "series"
    ask["page"]      1, the page of results to start at
    ask["year"]      1927, or None
    ask["id"]        the catalog's ID, such as "tt0017136"
    ask["format"]    the file format to prefer: "mkv", "mp4", "webm", "mov", "avi", or None for any
    ask["size_from"], ask["size_to"]  the sizes to prefer for each film or episode, in bytes, or None
    ask["size_max"]  the largest one may be, in bytes, or None. Den doesn't save a larger one
    ask["choice"]    the "id" of the one that was picked from your list, or None. Return that one's dict
    ask["work"]      an empty folder to put files in; it is deleted afterwards

    print() what it does: the admin page shows it under Logs. print("42%") moves the progress bar.
    """
    # Placeholder: ask your endpoint here. With ask["choice"], ask it for that one.
    print("The default store is only a start, and has no titles.")
    return None


def download(ask, found):
    """Gets the one process() found, or the one that was picked. Gives back the path of the file or folder in ask["work"]."""
    raise NotImplementedError  # Placeholder: get it from your endpoint here, in chunks.
