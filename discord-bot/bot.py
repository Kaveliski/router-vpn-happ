import discord
from discord.ext import commands
import os

intents = discord.Intents.default()
intents.message_content = True
intents.members = True

bot = commands.Bot(command_prefix='!', intents=intents)

# Замените на ID ваших каналов в Discord-сервере
BUG_CHANNEL_ID = int(os.getenv('BUG_CHANNEL_ID', '0'))
SUGGEST_CHANNEL_ID = int(os.getenv('SUGGEST_CHANNEL_ID', '0'))

@bot.event
async def on_ready():
    print(f'Бот запущен как {bot.user}')

@bot.command()
async def bug(ctx, *, description: str):
    """Сообщить об ошибке"""
    channel = bot.get_channel(BUG_CHANNEL_ID)
    if channel:
        embed = discord.Embed(title='🐛 Новый баг', color=discord.Color.red())
        embed.add_field(name='От', value=ctx.author.mention, inline=False)
        embed.add_field(name='Описание', value=description, inline=False)
        embed.add_field(name='Сервер', value=ctx.guild.name if ctx.guild else 'Личные сообщения', inline=False)
        msg = await channel.send(embed=embed)
        await msg.add_reaction('🔴')  # критический
        await msg.add_reaction('🟡')  # средний
        await msg.add_reaction('🟢')  # низкий
        await ctx.send('Баг отправлен в канал разработки.')
    else:
        await ctx.send('Канал для багов не найден.')

@bot.command()
async def error(ctx, *, description: str):
    """Сообщить об ошибке (альтернативное название)"""
    await bug(ctx, description=description)

@bot.command()
async def suggest(ctx, *, idea: str):
    """Предложение по улучшению"""
    channel = bot.get_channel(SUGGEST_CHANNEL_ID)
    if channel:
        embed = discord.Embed(title='💡 Новое предложение', color=discord.Color.blue())
        embed.add_field(name='От', value=ctx.author.mention, inline=False)
        embed.add_field(name='Идея', value=idea, inline=False)
        msg = await channel.send(embed=embed)
        await msg.add_reaction('👍')
        await msg.add_reaction('👎')
        await ctx.send('Предложение отправлено.')
    else:
        await ctx.send('Канал для предложений не найден.')

@bot.command()
async def help_bot(ctx):
    """Помощь по боту"""
    embed = discord.Embed(title='🤖 Помощь по боту', color=discord.Color.green())
    embed.add_field(name='!bug <описание>', value='Сообщить об ошибке', inline=False)
    embed.add_field(name='!error <описание>', value='Сообщить об ошибке (дубль)', inline=False)
    embed.add_field(name='!suggest <идея>', value='Предложение по улучшению', inline=False)
    await ctx.send(embed=embed)

bot.run(os.getenv('DISCORD_BOT_TOKEN', 'ВАШ_ТОКЕН_БОТА'))
